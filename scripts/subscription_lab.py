"""Local HTTPS subscription directory. All private material stays in .dart_tool."""
import argparse
import base64
import datetime
import functools
import hashlib
import http.server
import importlib.util
import ipaddress
import json
import os
from pathlib import Path
import ssl
import time

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519
from cryptography.x509.oid import NameOID, ExtendedKeyUsageOID

ROOT = Path(__file__).resolve().parents[1]
LAB = Path(os.environ.get('MIOHERE_LAB_DIR', ROOT / '.dart_tool/subscriptions-lab')).resolve()
spec = importlib.util.spec_from_file_location('material', ROOT / 'scripts/subscription_material.py')
material = importlib.util.module_from_spec(spec)
spec.loader.exec_module(material)

def seed(name):
    path = LAB / 'private' / f'{name}.key'
    if not path.exists():
        path.write_text(ed25519.Ed25519PrivateKey.generate().private_bytes_raw().hex(),encoding='ascii')
        os.chmod(path,0o600)
    return material.key(path)

def prepare():
    (LAB/'private').mkdir(parents=True,exist_ok=True)
    public = LAB/'public'
    public.mkdir(exist_ok=True)
    now = int(time.time())
    issuer = seed('miohere-demo-issuer')
    unknown = seed('other-demo-issuer')
    packages=[]
    for slug,name,mode in [
        ('aalto','Aalto University (TEST)','miohere'),
        ('club','Local Hiking Club (TEST)','self'),
        ('other','Other Issuer Institution (TEST)','unknown'),
        ('expired','Expired Certification (TEST)','expired')]:
        p=material.create(seed(slug+'-identity'),seed(slug+'-publisher'),name,
                          'https://example.org',now-3600,now+365*86400,'lab-identity-'+slug,description=('Campus information, events and facility notices for students, staff and visitors. Demonstration material, not an official university channel.' if slug=='aalto' else 'Trail conditions and outdoor notices for walkers and nature enthusiasts. Demonstration material.' if slug=='club' else 'Example community announcements used to test institution identity verification. Demonstration material.'))
        if mode != 'self':
            material.endorse(p,unknown if mode=='unknown' else issuer,
                             now-7200,now-3600 if mode=='expired' else now+30*86400,'lab-endorsement-'+slug)
        (public/f'{slug}.miohere-subscription').write_text(json.dumps(p,ensure_ascii=False,indent=2),encoding='utf-8')
        packages.append(p)
    tampered=json.loads(json.dumps(packages[0]))
    tampered['identity']['name']='Forged University (TEST)'
    (public/'tampered.miohere-subscription').write_text(json.dumps(tampered),encoding='utf-8')
    (public/'directory.json').write_text(json.dumps({'type':'miohere.subscription-directory','version':1,'packages':packages,'categories':{'sha256:'+hashlib.sha256(bytes.fromhex(p['identity']['public_key'])).hexdigest():('Education' if 'University' in p['identity']['name'] else 'Outdoors' if 'Hiking' in p['identity']['name'] else 'Community') for p in packages}},ensure_ascii=False),encoding='utf-8')
    (public/'raw-public-key.pub').write_text(seed('raw-publisher').public_key().public_bytes_raw().hex(),encoding='ascii')
    ca_key = ec.generate_private_key(ec.SECP256R1())
    name=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'MioHere local test CA')])
    start=datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(minutes=5)
    ca=x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(ca_key.public_key()).serial_number(x509.random_serial_number()).not_valid_before(start).not_valid_after(start+datetime.timedelta(days=30)).add_extension(x509.BasicConstraints(ca=True,path_length=0),critical=True).add_extension(x509.SubjectKeyIdentifier.from_public_key(ca_key.public_key()),critical=False).add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(ca_key.public_key()),critical=False).add_extension(x509.KeyUsage(digital_signature=True,content_commitment=False,key_encipherment=False,data_encipherment=False,key_agreement=False,key_cert_sign=True,crl_sign=True,encipher_only=False,decipher_only=False),critical=True).sign(ca_key,hashes.SHA256())
    server_key=ec.generate_private_key(ec.SECP256R1())
    server_name=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'localhost')])
    cert=x509.CertificateBuilder().subject_name(server_name).issuer_name(name).public_key(server_key.public_key()).serial_number(x509.random_serial_number()).not_valid_before(start).not_valid_after(start+datetime.timedelta(days=7)).add_extension(x509.BasicConstraints(ca=False,path_length=None),critical=True).add_extension(x509.SubjectKeyIdentifier.from_public_key(server_key.public_key()),critical=False).add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(ca_key.public_key()),critical=False).add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]),critical=False).add_extension(x509.SubjectAlternativeName([x509.DNSName('localhost'),x509.IPAddress(ipaddress.ip_address('127.0.0.1'))]),critical=False).sign(ca_key,hashes.SHA256())
    (LAB/'ca.pem').write_bytes(ca.public_bytes(serialization.Encoding.PEM))
    (LAB/'private/server.pem').write_bytes(cert.public_bytes(serialization.Encoding.PEM)+server_key.private_bytes(serialization.Encoding.PEM,serialization.PrivateFormat.PKCS8,serialization.NoEncryption()))
    public_key=issuer.public_key().public_bytes_raw()
    defines={'MIOHERE_TEST_ENVIRONMENT':'true','MIOHERE_FIRMWARE_URL':'https://localhost:8443/firmware/catalog.json','MIOHERE_DIRECTORY_URL':'https://localhost:8443/directory.json',
             'MIOHERE_ISSUER_KEYS':json.dumps({hashlib.sha256(public_key).hexdigest():public_key.hex()}),
             'MIOHERE_DEV_CA_PEM':base64.b64encode((LAB/'ca.pem').read_bytes()).decode()}
    (LAB/'defines.json').write_text(json.dumps(defines),encoding='utf-8')
    print('Prepared public packages and debug defines:',LAB,flush=True)

def serve(recovery_vault=None, port=8443):
    recovery = None
    if recovery_vault:
        from recovery_service import RecoveryService, FactoryBackend
        cli_value = os.environ.get('MIOHERE_ISSUER_CLI')
        if not cli_value:
            raise RuntimeError('Set MIOHERE_ISSUER_CLI to an external issuer CLI assembly when enabling recovery')
        cli = Path(cli_value).expanduser().resolve()
        if not cli.is_file():
            raise RuntimeError('MIOHERE_ISSUER_CLI does not identify an existing assembly')
        backend = FactoryBackend(recovery_vault, cli)
        recovery = RecoveryService(backend.work/'recovery.sqlite3', backend, origin=f'https://localhost:{port}')
    class Handler(http.server.SimpleHTTPRequestHandler):
        def do_POST(self):
            from recovery_service import RecoveryDenied
            try:
                length = int(self.headers.get('Content-Length', '-1'))
                if (not recovery or self.path not in ('/recovery/challenge','/recovery/restore','/recovery/revoke') or
                    not 0 < length <= 8192 or self.headers.get('Transfer-Encoding') or
                    self.headers.get_content_type() != 'application/json'):
                    raise RecoveryDenied()
                self.connection.settimeout(10)
                raw = self.rfile.read(length)
                if len(raw) != length:
                    raise RecoveryDenied()
                response = recovery.handle(self.path,json.loads(raw),self.client_address[0])
                data = json.dumps(response).encode()
                self.send_response(200)
            except Exception:
                # Never expose exception data, vault paths, proof contents or
                # CLI diagnostics through the public API.
                data = b'{"error":"recovery_unavailable"}'
                self.send_response(403)
            self.send_header('Content-Type','application/json')
            self.send_header('Content-Length',str(len(data)))
            self.send_header('Cache-Control','no-store')
            self.send_header('Connection','close')
            self.end_headers()
            self.wfile.write(data)
            self.close_connection = True
    handler=functools.partial(Handler,directory=str(LAB/'public'))
    server=http.server.ThreadingHTTPServer(('127.0.0.1',port),handler)
    context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(LAB/'private/server.pem')
    server.socket=context.wrap_socket(server.socket,server_side=True)
    print(f'Local test directory: https://localhost:{port}/directory.json',flush=True)
    server.serve_forever()

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action',choices=['prepare','serve'])
    parser.add_argument('--recovery-vault',help='Privileged issuance vault; never placed under public/')
    parser.add_argument('--port',type=int,default=8443)
    args=parser.parse_args()
    prepare() if args.action=='prepare' else serve(args.recovery_vault,args.port)
