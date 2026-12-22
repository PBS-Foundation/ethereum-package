"""Derive the ephemeral genesis builder at m/12381/3600/0/0/0 (EIP-2333)."""
import hashlib
import hmac
import sys


def expand(salt, ikm, info, blocks):
    prk = hmac.digest(salt, ikm, 'sha256')
    previous = b''
    for i in range(1, blocks + 1):
        previous = hmac.digest(prk, previous + info + bytes([i]), 'sha256')
        yield previous


def key(ikm):
    salt = b'BLS-SIG-KEYGEN-SALT-'
    scalar = 0
    while not scalar:
        salt = hashlib.sha256(salt).digest()
        material = b''.join(expand(salt, ikm + bytes(1), bytes([0, 48]), 2))[:48]
        scalar = int.from_bytes(material, 'big') % 0x73eda753299d7d483339d80809a1d80553bda402fffe5bfeffffffff00000001
    return scalar.to_bytes(32, 'big')


sk = key(hashlib.pbkdf2_hmac('sha512', sys.argv[1].encode(), b'mnemonic', 2048))
for index in (12381, 3600, 0, 0, 0):
    lamport = hashlib.sha256()
    for part in (sk, bytes(x ^ 255 for x in sk)):
        for block in expand(index.to_bytes(4, 'big'), part, b'', 255):
            lamport.update(hashlib.sha256(block).digest())
    sk = key(lamport.digest())
with open('/relay-key', 'w') as out:
    out.write('0x' + sk.hex())
