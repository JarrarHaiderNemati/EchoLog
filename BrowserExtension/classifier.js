// Pure local classifier; no external request or account access.
const EchoLogClassifier = (() => {
  const relevant = /\b(?:naats?|nasheeds?|kalams?|manqabats?|hamd|munajat|manqabat|durood|darood|salawat|marsiya|qasida|qaseeda|qawwali|nashid)\b|نعت|کلام|حمد|منقبت|نشید|نشيد|مدح|قصیدہ/iu;
  const excluded = /\b(?:cricket|chess|football|gaming|gameplay|podcast|interview|tutorial|lecture|reaction|review|news|highlights|trailer|vlog|behind the scenes|making of|explained|analysis|match highlights)\b/iu;
  const reciter = /^(?:hafiz tahir qadri|hafiz ahsan qadri|hafiz jalabeeb qadri|sahil raza qadri|ghulam mustafa qadri|anas ikram|sibtain haider|yasir soharwardi)(?:\s+(?:official|lyrical videos))?$/iu;
  function accepts(meta = {}) {
    const category = String(meta.category || "").trim().toLowerCase();
    const title = String(meta.title || "");
    const author = String(meta.author || "").trim();
    const type = String(meta.musicVideoType || "").toUpperCase();
    if (excluded.test(title) || /PODCAST/.test(type)) return false;
    if (category === "music" || category === "10") return true;
    if (["sports","17","gaming","20","news & politics","25","science & technology","28","howto & style","26"].includes(category)) return false;
    if (/MUSIC_VIDEO_TYPE_(?:ATV|OMV|UGC|OFFICIAL_SOURCE_MUSIC|AUDIO_TRACK)/.test(type)) return true;
    if (relevant.test(title)) return true;
    if (reciter.test(author)) return true;
    return meta.host === "music.youtube.com" && !category && !type;
  }
  return {accepts};
})();
