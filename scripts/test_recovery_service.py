"""Synthetic-only recovery API tests; no production vault or hardware access."""
import base64
import copy
from pathlib import Path
import struct
import tempfile
import unittest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ed25519, x25519
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from recovery_service import RecoveryService, RecoveryDenied, transcript


class Backend:
    def __init__(self, proof):
        self.proof, self.builds, self.allowed = proof, 0, True
    def verify(self, proof):
        if proof != self.proof or not self.allowed:
            raise RecoveryDenied()
    def build(self, proof, request_id):
        self.verify(proof)
        self.builds += 1
        return b'SYNTHETIC restoration material'


class RecoveryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.database = Path(self.temp.name)/'state.sqlite'
        self.private = ed25519.Ed25519PrivateKey.generate()
        public = self.private.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        self.uid, self.cid = b'0011223344556677', bytes(range(16))
        device = b'TEST-ONLY'
        self.proof = b'MHRC\x01'+self.uid+public+self.cid+struct.pack('<I',1)+bytes([len(device)])+device+bytes(32)
        self.receiver = x25519.X25519PrivateKey.generate()
        self.request = b'MHRQ\x01'+self.uid+bytes(range(16))+self.receiver.public_key().public_bytes(serialization.Encoding.Raw,serialization.PublicFormat.Raw)
        self.backend = Backend(self.proof)
        self.now = 1800000000
        self.service = RecoveryService(self.database,self.backend,clock=lambda:self.now)

    def tearDown(self):
        self.service.db.close()
        self.temp.cleanup()

    def challenge(self, purpose='restore', receiver=None):
        receiver = (self.request if purpose=='restore' else b'') if receiver is None else receiver
        return self.service.handle('/recovery/challenge', {'proof':base64.b64encode(self.proof).decode(),
            'purpose':purpose,'receiver':base64.b64encode(receiver).decode()})

    def signed(self, challenge, purpose=1, receiver=None):
        receiver = (self.request if purpose==1 else b'') if receiver is None else receiver
        msg = transcript(purpose,bytes.fromhex(challenge['request_id']),base64.b64decode(challenge['nonce']),
            self.uid,self.cid,receiver,challenge['expires'],challenge['origin'])
        return {'request_id':challenge['request_id'],'signature':base64.b64encode(self.private.sign(msg)).decode()}

    def test_restore_is_target_encrypted_and_one_use_across_restart(self):
        ch = self.challenge()
        signed = self.signed(ch)
        result = self.service.handle('/recovery/restore',signed)
        wire = base64.b64decode(result['bundle'])
        shared = self.receiver.exchange(x25519.X25519PublicKey.from_public_bytes(wire[37:69]))
        key = HKDF(algorithm=hashes.SHA256(),length=32,salt=self.request[21:37],
            info=b'MioHere/device-restoration/v1'+self.uid+self.request[37:]+wire[37:69]).derive(shared)
        self.assertEqual(ChaCha20Poly1305(key).decrypt(wire[69:81],wire[83:],wire[:83]),b'SYNTHETIC restoration material')
        self.assertEqual(self.backend.builds,1)
        self.service.db.close()
        self.service = RecoveryService(self.database,self.backend,clock=lambda:self.now)
        with self.assertRaises(RecoveryDenied):
            self.service.handle('/recovery/restore',signed)
        self.assertEqual(self.backend.builds,1)

    def test_wrong_signature_expiry_changed_receiver_and_revocation(self):
        ch = self.challenge()
        wrong = self.signed(ch,receiver=self.request[:-1]+bytes([self.request[-1]^1]))
        with self.assertRaises(RecoveryDenied):
            self.service.handle('/recovery/restore',wrong)
        ch = self.challenge()
        self.now += 61
        with self.assertRaises(RecoveryDenied):
            self.service.handle('/recovery/restore',self.signed(ch))
        ch = self.challenge()
        self.backend.allowed = False
        with self.assertRaises(RecoveryDenied):
            self.service.handle('/recovery/restore',self.signed(ch))
        self.assertEqual(self.backend.builds,0)

    def test_revoke_is_authenticated_persisted_and_blocks_pending_restore(self):
        pending = self.challenge()
        ch = self.challenge('revoke')
        with self.assertRaises(RecoveryDenied):
            self.service.handle('/recovery/restore',self.signed(ch,2))
        result = self.service.handle('/recovery/revoke',self.signed(ch,2))
        self.assertTrue(result['revoked'])
        with self.assertRaises(RecoveryDenied):
            self.service.handle('/recovery/restore',self.signed(pending))
        with self.assertRaises(RecoveryDenied):
            self.challenge()
        self.assertEqual(self.backend.builds,0)

    def test_unknown_proof_wrong_target_and_rate_bound(self):
        with self.assertRaises(RecoveryDenied):
            self.challenge(receiver=self.request[:5]+b'FFFFFFFFFFFFFFFF'+self.request[21:])
        self.proof = self.proof[:-1]+b'\x01'
        with self.assertRaises(RecoveryDenied):
            self.challenge()
        for _ in range(18):
            with self.assertRaises(RecoveryDenied):
                self.service.handle('/unknown',{})
        with self.assertRaises(RecoveryDenied):
            self.challenge()
        self.assertEqual(self.backend.builds,0)


if __name__=='__main__':
    unittest.main()
