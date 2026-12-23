const assert=require("node:assert/strict"),vm=require("node:vm"),fs=require("node:fs");
const code=fs.readFileSync("BrowserExtension/classifier.js","utf8");
const accept=vm.runInNewContext(code+"\nEchoLogClassifier.accepts");
[
 [{title:"Hajj Ke Liye Jaunga",category:"Music"},true],
 [{title:"New Hajj Kalam 2026",category:"People & Blogs"},true],
 [{title:"Bhar Do Jholi Meri Ya Muhammad",author:"Sibtain Haider"},true],
 [{title:"Cummins bowling",category:"Sports"},false],
 [{title:"Chess openings explained",category:"Education"},false],
 [{title:"Reciter interview",category:"Music"},false],
 [{title:"Daily vlog",author:"Hafiz Tahir Qadri"},false],
 [{title:"Random video"},false],
 [{title:"Test podcast",host:"music.youtube.com"},false],
 [{title:"Live performance",musicVideoType:"MUSIC_VIDEO_TYPE_OMV"},true],
 [{title:"نعت رسول",category:"Entertainment"},true]
].forEach(([m,expected])=>assert.equal(accept(m),expected,JSON.stringify(m)));
console.log("PASS: category, religious title, reciter, unrelated video and podcast filters");
