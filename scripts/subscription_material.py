"""Signed public institution subscription packages. Private seeds stay on host."""
import argparse
import hashlib
import json
from pathlib import Path
import time

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

IDENTITY_DOMAIN = b'miohere.identity.v1\0'
ENDORSEMENT_DOMAIN = b'miohere.endorsement.v1\0'
GRANT_DOMAIN = b'MioHere.publisher.v1\0'

def canonical(value):
    def check(v):
        if v is None or isinstance(v,(str,bool)): return
        if isinstance(v,int) and abs(v)<=9007199254740991: return
        if isinstance(v,list):
            for item in v: check(item)
            return
        if isinstance(v,dict) and all(isinstance(k,str) and k and all(32<=ord(c)<=126 for c in k) for k in v):
            for item in v.values(): check(item)
            return
        raise ValueError('Canonical material supports ASCII object keys and safe integers, no floats')
    check(value)
    return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode('utf-8')

def key(path):
    return Ed25519PrivateKey.from_private_bytes(bytes.fromhex(Path(path).read_text('ascii').strip()))

def create(root, publisher, name, website, start, end, serial, description=''):
    public = root.public_key().public_bytes_raw()
    publishing = publisher.public_key().public_bytes_raw()
    if public == publishing: raise ValueError('Use a separate publisher signing key')
    if not 0 <= start < end <= 0xffffffff: raise ValueError('Invalid validity window')
    identity = {'schema':1,'name':name,'public_key':public.hex(),'website':website,
                'not_before':start,'not_after':end,'serial':serial}
    if len(description)>4000: raise ValueError('Description exceeds 4000 characters')
    if description: identity['description']=description
    import struct
    grant = {'public_key':publishing.hex(),'not_before':start,'not_after':end,
             'signature':root.sign(GRANT_DOMAIN+public+publishing+struct.pack('<II',start,end)).hex()}
    return {'type':'miohere.institution-subscription','version':1,'identity':identity,
            'identity_signature':root.sign(IDENTITY_DOMAIN+canonical(identity)).hex(),
            'publishers':[grant],'endorsements':[]}

def endorse(package, issuer, start, end, serial):
    public = issuer.public_key().public_bytes_raw()
    claim = {'schema':1,'issuer_key_id':hashlib.sha256(public).hexdigest(),
             'identity_sha256':hashlib.sha256(canonical(package['identity'])).hexdigest(),
             'not_before':start,'not_after':end,'serial':serial}
    package['endorsements'].append({'claim':claim,'signature':issuer.sign(ENDORSEMENT_DOMAIN+canonical(claim)).hex()})
    return package

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    commands=parser.add_subparsers(dest='command',required=True)
    new=commands.add_parser('create')
    new.add_argument('--root-key',required=True)
    new.add_argument('--publisher-key',required=True)
    new.add_argument('--name',required=True)
    new.add_argument('--website',default='')
    new.add_argument('--description',default='')
    new.add_argument('--not-before',type=int,default=int(time.time())-60)
    new.add_argument('--not-after',type=int,required=True)
    new.add_argument('--serial',required=True)
    new.add_argument('--output',required=True,type=Path)
    issue=commands.add_parser('endorse')
    issue.add_argument('--input',required=True,type=Path)
    issue.add_argument('--issuer-key',required=True)
    issue.add_argument('--not-before',type=int,required=True)
    issue.add_argument('--not-after',type=int,required=True)
    issue.add_argument('--serial',required=True)
    issue.add_argument('--output',required=True,type=Path)
    args=parser.parse_args()
    if args.command=='create':
        document=create(key(args.root_key),key(args.publisher_key),args.name,args.website,
                        args.not_before,args.not_after,args.serial,args.description)
    else:
        document=endorse(json.loads(args.input.read_text('utf-8')),key(args.issuer_key),
                         args.not_before,args.not_after,args.serial)
    with args.output.open('x',encoding='utf-8') as output:
        json.dump(document,output,ensure_ascii=False,indent=2)
        output.write('\n')
    print(args.output)

if __name__=='__main__': main()
