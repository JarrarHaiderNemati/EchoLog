const token = document.getElementById("token"), status = document.getElementById("status"), last = document.getElementById("last");
let updating = false;
async function show() {
  if (updating) return;
  updating = true;
  try {
    const data = await chrome.storage.local.get(["token","pending"]);
    const queued = (data.pending?.length || 0) + " queued";
    if (!data.token) {
      last.textContent = "";
      status.textContent = "Enter your pairing code · " + queued;
      return;
    }
    last.textContent = "Checking current history…";
    const res = await fetch("http://127.0.0.1:17381/status", {
      method:"POST", headers:{"Content-Type":"application/json"},
      body:JSON.stringify({token:data.token}), signal:AbortSignal.timeout(2000)
    });
    if (res.status === 403) {
      status.textContent = "Pairing code rejected · " + queued;
      last.textContent = "";
      return;
    }
    if (!res.ok) throw Error();
    const history = await res.json();
    status.textContent = "Mac app detected · paired · " + queued;
    last.textContent = history.lastRecorded ? "Last recorded: " + history.lastRecorded : "No recorded online plays.";
  } catch {
    status.textContent = "Mac app or history unavailable. Plays will queue locally.";
    last.textContent = "";
  } finally { updating = false; }
}
document.getElementById("save").onclick=async()=>{
  const code=token.value.trim();
  if(!code){status.textContent="Enter the pairing code.";return;}
  await chrome.storage.local.set({token:code});
  chrome.runtime.sendMessage({type:"flush"},()=>show());
};
(async () => {
  const saved = await chrome.storage.local.get("token");
  token.value = saved.token || "";
  await chrome.storage.local.remove("lastDelivered");
  await show();
  setInterval(show, 3000);
})();
