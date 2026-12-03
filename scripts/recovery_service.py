"""Local recovery API. Issuance vault is privileged and is never served over HTTP.

The phone signs a bounded, purpose/origin/receiver-bound one-use challenge.
Only after that signature is verified can the factory backend build material.
"""
import base64
import hashlib
import json
import os
from pathlib import Path
import secrets
import sqlite3
import struct
import subprocess
import threading
import time
from urllib.parse import urlsplit

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ed25519, x25519
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.hkdf import HKDF


class RecoveryDenied(Exception):
    pass


def decode(value, low, high=None):
    if not isinstance(value, str) or len(value) > 2048:
        raise RecoveryDenied()
    try:
        result = base64.b64decode(value, validate=True)
    except (ValueError, TypeError):
        raise RecoveryDenied() from None
    if not low <= len(result) <= (low if high is None else high):
        raise RecoveryDenied()
    return result


def proof_identity(proof):
    if not 107 <= len(proof) <= 169 or proof[:5] != b'MHRC\x01' or proof[73] == 0 or len(proof) != 106+proof[73]:
        raise RecoveryDenied()
    return proof[5:21], proof[53:69], proof[21:53]


def transcript(purpose, request_id, nonce, uid, cid, receiver, expires, origin):
    return (b'MioHere/device-recovery-challenge/v1\0'+bytes([purpose])+
            request_id+nonce+uid+cid+hashlib.sha256(receiver).digest()+
            struct.pack('<I', expires)+hashlib.sha256(origin.encode('ascii')).digest())


def seal(receiver, plain):
    if len(receiver) != 69 or receiver[:5] != b'MHRQ\x01' or not 1 <= len(plain) <= 925:
        raise RecoveryDenied()
    private = x25519.X25519PrivateKey.generate()
    public = private.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    try:
        shared = private.exchange(x25519.X25519PublicKey.from_public_bytes(receiver[37:69]))
    except ValueError:
        raise RecoveryDenied() from None
    key = HKDF(algorithm=hashes.SHA256(), length=32, salt=receiver[21:37],
               info=b'MioHere/device-restoration/v1'+receiver[5:21]+receiver[37:69]+public).derive(shared)
    iv = os.urandom(12)
    header = b'MHRB\x01'+receiver[5:37]+public+iv+struct.pack('<H', len(plain))
    return header+ChaCha20Poly1305(key).encrypt(iv, plain, header)


class FactoryBackend:
    def __init__(self, vault, cli):
        self.vault, self.cli = Path(vault).resolve(), Path(cli).resolve()
        self.work = self.vault/'recovery-service'
        self.work.mkdir(exist_ok=True)

    def _call(self, command, proof, request_id=None):
        # A proof is public authorization metadata, not a seed. Temporary names
        # are server-generated and never derived from client path strings.
        path = self.work/(secrets.token_hex(16)+'.proof')
        try:
            path.write_bytes(proof)
            args = ['dotnet', str(self.cli), command, '--root', str(self.vault), '--proof-file', str(path)]
            if request_id:
                args += ['--request-id', request_id]
            result = subprocess.run(args, capture_output=True, timeout=25, check=False)
            if result.returncode != 0 or len(result.stdout) > 8192:
                raise RecoveryDenied()
            return json.loads(result.stdout)
        except (OSError, ValueError, subprocess.SubprocessError):
            raise RecoveryDenied() from None
        finally:
            path.unlink(missing_ok=True)

    def verify(self, proof):
        return self._call('verify-recovery-proof', proof)

    def verify_owner(self, proof):
        return self._call('verify-recovery-owner', proof)

    def build(self, proof, request_id):
        result = self._call('build-restoration', proof, request_id)
        path = (self.vault/'restorations'/request_id/'bundle.ihmr').resolve()
        if path.parent.parent != self.vault/'restorations' or path.stat().st_size > 925:
            raise RecoveryDenied()
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != result['bundle_sha256']:
            raise RecoveryDenied()
        return data


class RecoveryService:
    def __init__(self, database, backend, origin='https://localhost:8443', clock=time.time):
        uri = urlsplit(origin)
        if uri.scheme != 'https' or not uri.hostname or uri.username or uri.password or uri.path or uri.query or uri.fragment:
            raise ValueError('Recovery origin must be a bare HTTPS origin')
        self.backend, self.origin, self.clock = backend, origin, clock
        self.lock = threading.Lock()
        self.db = sqlite3.connect(database, check_same_thread=False)
        self.db.executescript('''
          CREATE TABLE IF NOT EXISTS challenges(id TEXT PRIMARY KEY, proof BLOB, receiver BLOB,
            purpose INTEGER, nonce BLOB, expires INTEGER, used INTEGER DEFAULT 0);
          CREATE TABLE IF NOT EXISTS revoked(uid BLOB, cid BLOB, PRIMARY KEY(uid,cid));
          CREATE TABLE IF NOT EXISTS attempts(peer TEXT, at INTEGER);
        ''')

    def handle(self, path, body, peer='local'):
        if not isinstance(body, dict):
            raise RecoveryDenied()
        with self.lock:
            now = int(self.clock())
            self.db.execute('DELETE FROM attempts WHERE at < ?', (now-60,))
            if self.db.execute('SELECT count(*) FROM attempts WHERE peer=?', (peer,)).fetchone()[0] >= 20:
                raise RecoveryDenied()
            self.db.execute('INSERT INTO attempts VALUES(?,?)', (peer, now))
            self.db.execute('DELETE FROM challenges WHERE expires < ?', (now-3600,))
            self.db.commit()
            if path == '/recovery/challenge':
                return self._challenge(body, now)
            if path in ('/recovery/restore', '/recovery/revoke'):
                return self._complete(body, now, 1 if path.endswith('/restore') else 2)
            raise RecoveryDenied()

    def _challenge(self, body, now):
        if set(body) != {'proof', 'purpose', 'receiver'} or body['purpose'] not in ('restore', 'revoke'):
            raise RecoveryDenied()
        proof = decode(body['proof'], 107, 169)
        uid, cid, public = proof_identity(proof)
        purpose = 1 if body['purpose'] == 'restore' else 2
        receiver = decode(body['receiver'], 69) if purpose == 1 else decode(body['receiver'], 0)
        if purpose == 1 and (receiver[:5] != b'MHRQ\x01' or receiver[5:21] != uid):
            raise RecoveryDenied()
        if self.db.execute('SELECT 1 FROM revoked WHERE uid=? AND cid=?', (uid, cid)).fetchone():
            raise RecoveryDenied()
        (getattr(self.backend, 'verify_owner', self.backend.verify) if purpose == 2 else self.backend.verify)(proof)
        request_id, nonce, expires = os.urandom(16), os.urandom(32), now+60
        self.db.execute('INSERT INTO challenges(id,proof,receiver,purpose,nonce,expires) VALUES(?,?,?,?,?,?)',
                        (request_id.hex(), proof, receiver, purpose, nonce, expires))
        self.db.commit()
        return {'request_id': request_id.hex(), 'nonce': base64.b64encode(nonce).decode(),
                'expires': expires, 'origin': self.origin}

    def _complete(self, body, now, purpose):
        if set(body) != {'request_id', 'signature'} or not isinstance(body['request_id'], str) or len(body['request_id']) != 32:
            raise RecoveryDenied()
        row = self.db.execute('SELECT proof,receiver,purpose,nonce,expires,used FROM challenges WHERE id=?',
                              (body['request_id'],)).fetchone()
        if row is None or row[2] != purpose or row[4] < now or row[5]:
            raise RecoveryDenied()
        proof, receiver, _, nonce, expires, _ = row
        uid, cid, public = proof_identity(proof)
        # Consume before expensive privileged work. Failed or interrupted work
        # requires a new device request; no replay can build a second package.
        self.db.execute('UPDATE challenges SET used=1 WHERE id=?', (body['request_id'],))
        self.db.commit()
        if self.db.execute('SELECT 1 FROM revoked WHERE uid=? AND cid=?', (uid, cid)).fetchone():
            raise RecoveryDenied()
        signature = decode(body['signature'], 64)
        try:
            ed25519.Ed25519PublicKey.from_public_bytes(public).verify(signature,
                transcript(purpose, bytes.fromhex(body['request_id']), nonce, uid, cid, receiver, expires, self.origin))
        except ValueError:
            raise RecoveryDenied() from None
        except Exception as error:
            from cryptography.exceptions import InvalidSignature
            if isinstance(error, InvalidSignature):
                raise RecoveryDenied() from None
            raise
        (getattr(self.backend, 'verify_owner', self.backend.verify) if purpose == 2 else self.backend.verify)(proof)
        if purpose == 2:
            self.db.execute('INSERT OR IGNORE INTO revoked VALUES(?,?)', (uid, cid))
            self.db.commit()
            return {'revoked': True}
        plain = self.backend.build(proof, body['request_id'])
        return {'bundle': base64.b64encode(seal(receiver, plain)).decode()}
