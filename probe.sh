#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT"
python3 -m pip install --quiet pycryptodome 2>/dev/null || pip install --quiet pycryptodome 2>/dev/null || true
python3 - <<'PY'
import json, urllib.request, time
from Crypto.Hash import keccak
def sel(sig):
    k=keccak.new(digest_bits=256); k.update(sig.encode()); return k.hexdigest()[:8]
def enc_addr(a): return a.lower().replace('0x','').rjust(64,'0')
def enc_u16(x): return hex(x)[2:].rjust(64,'0')
chains={
 'arbitrum': ('0xab24A3306748e72520Db800c3e93d6c861D1BA49','0xa4b1',['https://arbitrum-one-rpc.publicnode.com','https://arb1.arbitrum.io/rpc','https://arbitrum.drpc.org']),
 'optimism': ('0x7CDAb80109D74372F1682ed0E4e65255f20ccbaA','0xa',['https://optimism-rpc.publicnode.com','https://mainnet.optimism.io','https://optimism.drpc.org']),
 'polygon': ('0xfaFb0fc30140D1071606489Ff36B9893F8db80bF','0x89',['https://polygon-bor-rpc.publicnode.com','https://polygon-rpc.com','https://polygon.drpc.org']),
 'bnb': ('0x771CaD61ec6Dfde4a67891E982CF433aCA1Af7C8','0x38',['https://bsc-rpc.publicnode.com','https://bsc-dataseed.binance.org','https://bsc.drpc.org']),
 'avalanche': ('0x771CaD61ec6Dfde4a67891E982CF433aCA1Af7C8','0xa86a',['https://avalanche-c-chain-rpc.publicnode.com','https://api.avax.network/ext/bc/C/rpc','https://avalanche.drpc.org']),
}
def rpc(ep, method, params, _id=[0]):
    _id[0]+=1
    req=urllib.request.Request(ep, data=json.dumps({'jsonrpc':'2.0','id':_id[0],'method':method,'params':params}).encode(), headers={'Content-Type':'application/json','User-Agent':'probe/1.0'})
    return json.loads(urllib.request.urlopen(req, timeout=25).read())
out={'ts':time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),'chains':{}}
for name,(addr,cid,eps) in chains.items():
    EP=None
    for ep in eps:
        try:
            r=rpc(ep,'eth_chainId',[])
            if r.get('result') and r['result'].lower()==cid.lower(): EP=ep; break
        except Exception as e: pass
    res={'endpoint':EP,'addr':addr}
    if EP is None:
        res['error']='no rpc'; out['chains'][name]=res; continue
    def call(method, params):
        try:
            r=rpc(EP, method, params); return r.get('result', r.get('error'))
        except Exception as e: return 'ERR:'+str(e)
    def ec(key, data):
        res[key]=call('eth_call',[{'to':addr,'data':data},'latest'])
    res['block']=call('eth_blockNumber',[])
    res['code_len']=(len(call('eth_getCode',[addr,'latest'] or '0x'))-2)//2
    res['balance']=call('eth_getBalance',[addr,'latest'])
    ec('hChainId','0x'+sel('hChainId()'))
    ec('owner','0x'+sel('owner()'))
    ec('router','0x'+sel('router()'))
    ec('wormholeEndpoint','0x'+sel('wormholeEndpoint()'))
    ec('consistency','0x'+sel('wormholeConsistencyLevel()'))
    ec('consistencyFast','0x'+sel('wormholeConsistencyLevelFast()'))
    for h in (1,2,3,4,5,6):
        ec(f'xChainRemotes({h})','0x'+sel('xChainRemotes(uint16)')+enc_u16(h))
        ec(f'permissionedRelayers({h})','0x'+sel('permissionedRelayers(uint16)')+enc_u16(h))
        ec(f'hChainToWormhole({h})','0x'+sel('hChainIdToWormholeChainId(uint16)')+enc_u16(h))
    out['chains'][name]=res
json.dump(out, open('/tmp/out/rpc.json','w'), indent=1)
print(json.dumps({k:{kk:vv for kk,vv in v.items() if kk in ('endpoint','error','block','consistency','consistencyFast','hChainId','router')} for k,v in out['chains'].items()}, indent=1))
PY
cat /tmp/out/rpc.json 2>/dev/null | head -c 500
