"""Independently verify synthetic files emitted by the Flutter recovery tests."""
import base64
import json
from pathlib import Path
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
from cryptography.hazmat.primitives.kdf.argon2 import Argon2id
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from recovery_service import transcript

output = Path(__file__).resolve().parents[1]/'.dart_tool/test-artifacts/recovery'
data = json.loads((output/'SYNTHETIC-recovery-challenge.json').read_text())
proof = base64.b64decode(data['proof'])
receiver = base64.b64decode(data['receiver'])
message = transcript(1, bytes.fromhex(data['request_id']),base64.b64decode(data['nonce']),
    proof[5:21],proof[53:69],receiver,data['expires'],data['origin'])
Ed25519PublicKey.from_public_bytes(proof[21:53]).verify(base64.b64decode(data['signature']),message)
file = json.loads((output/'SYNTHETIC-TEST-ONLY.miohere-recovery').read_bytes())
key = Argon2id(salt=base64.b64decode(file['salt']),length=32,iterations=3,lanes=1,memory_cost=65536).derive(b'TEST ONLY recovery passphrase')
aad = f"{file['type']}/1;{file['kdf']};{file['cipher']};{file['salt']};{file['nonce']}".encode()
plain = ChaCha20Poly1305(key).decrypt(base64.b64decode(file['nonce']),
    base64.b64decode(file['ciphertext'])+base64.b64decode(file['tag']),aad)
value = json.loads(plain)
assert value['schema'] == 1 and set(value) == {'schema','proof','seed','created_at'}
restored = base64.b64decode(value['proof'])
assert restored[:5] == b'MHRC\x01' and restored[5:21] == b'0011223344556677'
print('Independent Python verified the Flutter recovery challenge signature and decrypted the production-profile Argon2id/AEAD synthetic export.')
