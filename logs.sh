#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT"
python3 -m pip install --quiet pycryptodome 2>/dev/null || true
python3 - <<'PY'
import json, urllib.request, time
from Crypto.Hash import keccak
def k(s):
    h=keccak.new(digest_bits=160); return None
def k256(s):
    h=keccak.new(digest_bits=256); h.update(s.encode()); return '0x'+h.hexdigest()
EPS=['https://eth.merkle.io','https://rpc.mevblocker.io','https://ethereum.blockpi.network/v1/rpc/public','https://eth-mainnet.public.blastapi.io','https://1rpc.io/eth','https://rpc.flashbots.net','https://eth.llamarpc.com','https://eth.drpc.org','https://rpc.payload.de','https://ethereum-rpc.publicnode.com']
def rpc(ep, method, params, _id=[0], timeout=60):
    _id[0]+=1
    req=urllib.request.Request(ep, data=json.dumps({'jsonrpc':'2.0','id':_id[0],'method':method,'params':params}).encode(), headers={'Content-Type':'application/json','User-Agent':'probe/1.0'})
    return json.loads(urllib.request.urlopen(req, timeout=timeout).read())
T={
 'caller': k256('UpdateXChainCallerAuthorization(address,uint16,bytes32,bool)'),
 'callee_messenger': k256('UpdateXChainMessengerCallerAuthorization(address,address,bool)'),
 'pool_messenger': k256('UpdateXChainMessengerAuthorization(address,address,bool)'),
 'xchain_pool': k256('UpdateXChainPoolAuthorization(address,uint16,bytes32,bool)'),
 'pool_auth': k256('UpdatePoolAuthorizaton(address,bool)'),
 'guardian': k256('UpdateLimitOrderGuardian(address)'),
}
router='0x55084ee0fef03f14a305cd24286359a35d735151'
out={'ts':time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),'topics':T,'tries':[]}
start=17500000
for ep in EPS:
    try:
        head=int(rpc(ep,'eth_blockNumber',[])['result'],16)
    except Exception as e:
        out['tries'].append({'ep':ep,'err':'blockNumber '+str(e)[:80]}); continue
    try:
        r=rpc(ep,'eth_getLogs',[{'address':router,'fromBlock':hex(start),'toBlock':hex(head),'topics':[list(T.values())]}])
        if 'error' in r:
            out['tries'].append({'ep':ep,'head':head,'err':str(r['error'])[:120]}); continue
        logs=r.get('result',[])
        out['ok']={'ep':ep,'head':head,'logs':logs}
        break
    except Exception as e:
        out['tries'].append({'ep':ep,'head':head,'err':str(e)[:120]}); continue
# if none did full range, try chunked 50k on first responder
if 'ok' not in out:
    for ep in EPS:
        try:
            head=int(rpc(ep,'eth_blockNumber',[])['result'],16)
            r=rpc(ep,'eth_getLogs',[{'address':router,'fromBlock':hex(head-50000),'toBlock':hex(head),'topics':[list(T.values())]}])
            if 'error' in r: continue
            logs=[]; a=start; step=200000; okep=ep
            while a<=head:
                b=min(a+step-1, head)
                try:
                    rr=rpc(ep,'eth_getLogs',[{'address':router,'fromBlock':hex(a),'toBlock':hex(b),'topics':[list(T.values())]}])
                except Exception as e:
                    rr={'error':str(e)}
                if 'error' in rr:
                    if step>10000: step//=4; continue
                    logs.append({'err':str(rr['error'])[:80],'from':a}); a=b+1; continue
                logs+=rr.get('result',[]); a=b+1
                if step<200000: step=min(200000, step*2)
            out['ok']={'ep':ep,'head':head,'logs':logs,'mode':'chunked'}
            break
        except Exception as e:
            out['tries'].append({'ep':ep,'chunk_try':str(e)[:100]}); continue
json.dump(out, open('/tmp/out/logs.json','w'), indent=1)
if 'ok' in out:
    print('OK', out['ok']['ep'], out['ok'].get('mode','full'), 'logs', len(out['ok']['logs']))
    for x in out['ok']['logs'][:100]: print(x.get('blockNumber'), x.get('topics',[None])[0][:14], x.get('data','')[:180])
else:
    print('NONE worked', json.dumps(out['tries'])[:1500])
PY
cat /tmp/out/logs.json 2>/dev/null | head -c 300
