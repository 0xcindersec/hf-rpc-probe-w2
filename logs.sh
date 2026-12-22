#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT"
python3 -m pip install --quiet pycryptodome 2>/dev/null || true
python3 - <<'PY'
import json, urllib.request, time, concurrent.futures
from Crypto.Hash import keccak
def k256(s):
    h=keccak.new(digest_bits=256); h.update(s.encode()); return '0x'+h.hexdigest()
def rpc(ep, method, params, timeout=40):
    req=urllib.request.Request(ep, data=json.dumps({'jsonrpc':'2.0','id':1,'method':method,'params':params}).encode(), headers={'Content-Type':'application/json','User-Agent':'probe/1.0'})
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
EPS=['https://rpc.mevblocker.io','https://eth.drpc.org','https://1rpc.io/eth']
out={'ts':time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),'topics':T,'ranges':{}}
EP=None; step=10000; head=None
for ep in EPS:
    try:
        head=int(rpc(ep,'eth_blockNumber',[])['result'],16)
        r=rpc(ep,'eth_getLogs',[{'address':router,'fromBlock':hex(head-5000),'toBlock':hex(head),'topics':[list(T.values())]}])
        if 'error' not in r:
            EP=ep; break
        else:
            out['ranges'].setdefault('tries',[]).append({'ep':ep,'err':str(r['error'])[:100]})
    except Exception as e:
        out['ranges'].setdefault('tries',[]).append({'ep':ep,'err':str(e)[:100]})
out['ep']=EP; out['head']=head
if EP:
    start=17500000
    ranges=[(a, min(a+step-1, head)) for a in range(start, head+1, step)]
    logs=[]; errs=[]
    def fetch(rg):
        a,b=rg
        for attempt in range(4):
            try:
                r=rpc(EP,'eth_getLogs',[{'address':router,'fromBlock':hex(a),'toBlock':hex(b),'topics':[list(T.values())]}])
                if 'error' in r:
                    if 'rate' in str(r['error']).lower(): time.sleep(2); continue
                    return ('err',a,str(r['error'])[:120])
                return ('ok',a,r.get('result',[]))
            except Exception as e:
                time.sleep(1.5*(attempt+1))
        return ('err',a,'retries')
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        for st,a,res in ex.map(fetch, ranges):
            if st=='ok': logs+=res
            else: errs.append((a,res))
    out['logs']=logs; out['errs']=errs[:50]; out['n_ranges']=len(ranges); out['n_errs']=len(errs)
json.dump(out, open('/tmp/out/logs.json','w'), indent=1)
print('EP',EP,'head',head,'nlogs',len(out.get('logs',[])),'errs',len(out.get('errs',[])))
for x in out.get('logs',[])[:120]:
    print(x.get('blockNumber'), x.get('topics',[None])[0][:18], x.get('data','')[:200])
PY
