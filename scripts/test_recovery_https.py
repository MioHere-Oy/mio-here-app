"""End-to-end HTTPS + actual factory CLI test using a disposable synthetic vault.

Never opens COM/BLE or writes an operational vault. Existing development CA is reused.
"""
import base64
import datetime
import hashlib
import hmac
import json
import os
from pathlib import Path
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ed25519, x25519
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from recovery_service import transcript

root = Path(__file__).resolve().parents[1]
cli_value = os.environ.get('MIOHERE_ISSUER_CLI')
if not cli_value:
    raise SystemExit('Optional integration test: set MIOHERE_ISSUER_CLI to an external issuer assembly')
cli = Path(cli_value).expanduser().resolve()
lab = Path(os.environ.get('MIOHERE_LAB_DIR', root/'.dart_tool/subscriptions-lab')).resolve()

def factory(*args):
    result = subprocess.run(['dotnet',str(cli),*args],capture_output=True,timeout=30)
    if result.returncode:
        raise AssertionError('Synthetic factory setup failed; no production material was used')

with tempfile.TemporaryDirectory(prefix='miohere-SYNTHETIC-recovery-https-') as temporary:
    vault = Path(temporary).resolve()
    factory('init-foundation','--root',str(vault),'--batch','TEST-ONLY','--root-key-id','miohere-test-root',
        '--manifest-key-id','miohere-test-manifest','--firmware-key-id','miohere-test-firmware')
    uid = b'0011223344556677'
    factory('build-manifest','--root',str(vault),'--hardware-uid',uid.decode(),
        '--auth-state','NO_KEY','--operator','SYNTHETIC-TEST','--station','NO-HARDWARE')
    manifests = list((vault/'packages/TEST-ONLY').glob('*/manifest.miohere.bin'))
    assert len(manifests)==1
    binary = manifests[0].read_bytes()
    did = manifests[0].parent.name
    ledger = vault/'ledgers/production-ledger.jsonl'
    latest = json.loads(ledger.read_text().splitlines()[-1])
    latest.update(event_type='PROVISIONED',status='PROVISIONED')
    with ledger.open('a',encoding='utf-8') as stream:
        stream.write(json.dumps(latest)+'\n')
    client = ed25519.Ed25519PrivateKey.generate()
    public = client.public_key().public_bytes(serialization.Encoding.Raw,serialization.PublicFormat.Raw)
    cid = bytes(range(16))
    proof = b'MHRC\x01'+uid+public+cid+binary[8:12]+bytes([len(did)])+did.encode()
    mac_key = HKDF(algorithm=hashes.SHA256(),length=32,salt=uid,info=b'MioHere/recovery-credential/v1').derive(binary[86:118])
    proof += hmac.new(mac_key,proof,hashlib.sha256).digest()
    receiver = x25519.X25519PrivateKey.generate()
    receiver_public = receiver.public_key().public_bytes(serialization.Encoding.Raw,serialization.PublicFormat.Raw)
    request = b'MHRQ\x01'+uid+bytes(range(1,17))+receiver_public
    with socket.socket() as port_socket:
        port_socket.bind(('127.0.0.1',0))
        port = port_socket.getsockname()[1]
    origin = f'https://localhost:{port}'
    context = ssl.create_default_context(cafile=str(lab/'ca.pem'))
    server = subprocess.Popen([sys.executable,str(root/'scripts/subscription_lab.py'),'serve',
        '--port',str(port),'--recovery-vault',str(vault)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    try:
        for _ in range(60):
            try:
                with urllib.request.urlopen(origin+'/directory.json',context=context,timeout=.5):
                    break
            except (OSError,urllib.error.URLError):
                if server.poll() is not None:raise AssertionError('Synthetic HTTPS service failed to start')
                time.sleep(.1)
        else:raise AssertionError('Synthetic HTTPS service start timed out')
        def post(path,body):
            data = json.dumps(body).encode()
            req = urllib.request.Request(origin+path,data=data,headers={'Content-Type':'application/json'})
            with urllib.request.urlopen(req,context=context,timeout=30) as response:
                assert response.headers['Cache-Control']=='no-store'
                return json.load(response)
        def authorize(purpose,device_request):
            challenge = post('/recovery/challenge',{'proof':base64.b64encode(proof).decode(),
                'purpose':purpose,'receiver':base64.b64encode(device_request).decode()})
            signed = transcript(1 if purpose=='restore' else 2,bytes.fromhex(challenge['request_id']),
                base64.b64decode(challenge['nonce']),uid,cid,device_request,challenge['expires'],origin)
            body = {'request_id':challenge['request_id'],'signature':base64.b64encode(client.sign(signed)).decode()}
            return post('/recovery/'+purpose,body),body
        response,replay = authorize('restore',request)
        sealed = base64.b64decode(response['bundle'])
        shared = receiver.exchange(x25519.X25519PublicKey.from_public_bytes(sealed[37:69]))
        key = HKDF(algorithm=hashes.SHA256(),length=32,salt=request[21:37],
            info=b'MioHere/device-restoration/v1'+uid+receiver_public+sealed[37:69]).derive(shared)
        plain = ChaCha20Poly1305(key).decrypt(sealed[69:81],sealed[83:],sealed[:83])
        assert plain[:6]==b'MHRM\x01\x02' and plain[6:22]==uid
        offset = 22
        for _ in range(plain[5]):
            kind,_,length = struct.unpack_from('<BBH',plain,offset);offset+=4
            value = plain[offset:offset+length];offset+=length
            issuer = ed25519.Ed25519PublicKey.from_public_bytes(bytes.fromhex((vault/'keys/manifest/miohere-test-manifest.public.hex').read_text().strip()))
            issuer.verify(value[-64:],value[:-64])
            if kind==0:
                assert value[86:118]==binary[86:118]
                assert value[118:118+len(did)]==did.encode()
        assert offset==len(plain)
        try:post('/recovery/restore',replay)
        except urllib.error.HTTPError as error:assert error.code==403
        else:raise AssertionError('Replay was accepted')
        assert authorize('revoke',b'')[0]['revoked'] is True
        try:authorize('restore',request)
        except urllib.error.HTTPError as error:assert error.code==403
        else:raise AssertionError('Revoked credential was accepted')
        print('HTTPS + actual C# factory CLI: original identity/seed restoration, issuer signatures, device-only encryption, replay rejection and credential revocation passed using a synthetic temporary vault.')
    finally:
        server.terminate()
        server.wait(timeout=10)
