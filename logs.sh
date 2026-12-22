#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT"
python3 -m pip install --quiet pycryptodome 2>/dev/null || pip install --quiet pycryptodome 2>/dev/null || true
python3 - <<'PY'
import json, urllib.request, time
from Crypto.Hash import keccak
def k(s):
    h=keccak.new(digest_bits=256); h.update(s.encode()); return '0x'+h.hexdigest()
EPS=['https://ethereum-rpc.publicnode.com','https://eth.llamarpc.com','https://eth.drpc.org','https://rpc.ankr.com/eth']
def rpc(ep, method, params, _id=[0]):
    _id[0]+=1
    req=urllib.request.Request(ep, data=json.dumps({'jsonrpc':'2.0','id':_id[0],'method':method,'params':params}).encode(), headers={'Content-Type':'application/json','User-Agent':'probe/1.0'})
    return json.loads(urllib.request.urlopen(req, timeout=40).read())
EP=None
for ep in EPS:
    try:
        r=rpc(ep,'eth_chainId',[])
        if r.get('result')=='0x1': EP=ep; break
    except Exception: pass
out={'ts':time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),'ep':EP}
if not EP:
    json.dump(out, open('/tmp/out/logs.json','w')); raise SystemExit
topics={
 'caller': k('UpdateXChainCallerAuthorization(address,uint16,bytes32,bool)'),
 'callee_messenger': k('UpdateXChainMessengerCallerAuthorization(address,address,bool)'),
 'pool_messenger': k('UpdateXChainMessengerAuthorization(address,address,bool)'),
 'xchain_pool': k('UpdateXChainPoolAuthorization(address,uint16,bytes32,bool)'),
 'pool_auth': k('UpdatePoolAuthorizaton(address,bool)'),
 'create_pool': k('CreatePool(address,address)'),
 'pool_creator': k('UpdatePoolCreatorAuthorization(address,bool)'),
}
out['topics']=topics
def get_logs(addr, topiclist, start=17000000):
    head=int(rpc(EP,'eth_blockNumber',[])['result'],16)
    logs=[]; a=start; step=200000
    while a<=head:
        b=min(a+step-1, head)
        try:
            r=rpc(EP,'eth_getLogs',[{'address':addr,'fromBlock':hex(a),'toBlock':hex(b),'topics':[topiclist]}])
            if 'error' in r:
                if step>2000: step//=5; continue
                logs.append({'err':str(r['error'])[:100],'from':a,'to':b}); a=b+1; continue
            logs+=r.get('result',[])
        except Exception as e:
            if step>2000: step//=5; continue
            logs.append({'err':str(e)[:80],'from':a,'to':b}); a=b+1; continue
        a=b+1
        if step<200000: step=min(200000, step*2)
    return logs, head
router='0x55084ee0fef03f14a305cd24286359a35d735151'
factory='0xde828fdc3f497f16416d1bb645261c7c6a62dab5'
l1,h=get_logs(router,[topics['caller'],topics['callee_messenger'],topics['pool_messenger'],topics['xchain_pool'],topics['pool_auth']])
out['router_logs']=l1; out['head']=h
l2,_=get_logs(factory,[topics['create_pool'],topics['pool_creator']])
out['factory_logs']=l2
json.dump(out, open('/tmp/out/logs.json','w'), indent=1)
print('router logs',len(l1),'factory logs',len(l2),'head',h)
for x in l1[:80]: print(x.get('blockNumber'),x.get('topics',[None])[0][:12],x.get('data','')[:200])
PY
