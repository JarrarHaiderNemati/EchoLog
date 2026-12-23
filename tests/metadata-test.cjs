const assert=require("node:assert/strict"),vm=require("node:vm"),fs=require("node:fs");
let handlers={}, out;
let response={videoDetails:{videoId:"current",title:"New Kalam",author:"Reciter"},microformat:{playerMicroformatRenderer:{category:"Music"}}};
const document={getElementById:()=>({getPlayerResponse:()=>response}),querySelector:()=>null,
 addEventListener:(n,f)=>handlers[n]=f,dispatchEvent:e=>{out=e.detail}};
class CustomEvent{constructor(type,opts){this.type=type;this.detail=opts.detail}}
vm.runInNewContext(fs.readFileSync("BrowserExtension/metadata.js","utf8"),{document,window:{ytInitialPlayerResponse:response},URL,CustomEvent});
handlers["echolog:metadata-request"]({detail:{id:"current"}});assert.equal(out.category,"Music");assert.equal(out.title,"New Kalam");
response={videoDetails:{videoId:"next",title:"Chess"},microformat:{playerMicroformatRenderer:{category:"Gaming"}}};
handlers["echolog:metadata-request"]({detail:{id:"next"}});assert.equal(out.category,"Gaming");
handlers["echolog:metadata-request"]({detail:{id:"unmatched"}});assert.equal(out.category,"");assert.equal(out.title,"");
console.log("PASS: current video verified; stale metadata rejected");
