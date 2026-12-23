let chain = Promise.resolve();
// Previously this cached a title even after the Mac history was reset.
chrome.storage.local.remove("lastDelivered");
const serialize = (fn) => { chain = chain.then(fn,fn); return chain; };
async function flush() {
  const {token, pending=[]} = await chrome.storage.local.get(["token","pending"]);
  if (!token || !pending.length) return;
  const left = [];
  for (let i=0;i<pending.length;i++) {
    const event = pending[i];
    try {
      const response = await fetch("http://127.0.0.1:17381/play", {method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({...event,token}),signal:AbortSignal.timeout(3000)});
      if (!response.ok) throw new Error("Bridge rejected event");
    } catch {
      left.push(...pending.slice(i)); break;
    }
  }
  await chrome.storage.local.set({pending:left});
}
chrome.runtime.onMessage.addListener((msg,sender,sendResponse)=>{
  if(msg.type==="play" && msg.event && sender.tab) {
    serialize(async()=>{
      const {pending=[]}=await chrome.storage.local.get("pending");
      if (!pending.some(e => e.id === msg.event.id)) pending.push(msg.event);
      await chrome.storage.local.set({pending});
      await flush();
    }).then(()=>sendResponse({ok:true}),()=>sendResponse({ok:false}));
    return true;
  }
  if(msg.type==="flush") { serialize(flush).then(()=>sendResponse({ok:true}),()=>sendResponse({ok:false})); return true; }
});
chrome.alarms.create("retry",{periodInMinutes:1});
chrome.alarms.onAlarm.addListener(()=>serialize(flush));
