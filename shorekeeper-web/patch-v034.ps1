$p = 'D:\VCP\ShorekeeperWeb\server.js'
$c = [System.IO.File]::ReadAllText($p)
if ($c.Contains('topic-activity')) { Write-Output 'ALREADY-PATCHED'; exit 0 }
$anchor = 'setInterval(()=>{ const s=sig();'
if (-not $c.Contains($anchor)) { Write-Output 'ANCHOR-NOT-FOUND'; exit 1 }
$block = @'

/* v0.3.4: all-topic sentry - light topic-activity broadcast for non-current topics */
let topicSigs = {};
function scanTopics(){
  let ents = [];
  try{ ents = fs.readdirSync(TOPICS_DIR, { withFileTypes: true }); }catch{ return; }
  for(const e of ents){
    if(!e.isDirectory()) continue;
    const fp = historyPath(e.name);
    let st; try{ st = fs.statSync(fp); }catch{ continue; }
    const s = st.mtimeMs + '|' + st.size;
    if(topicSigs[e.name] !== undefined && topicSigs[e.name] !== s && e.name !== currentTopic.id){
      try{
        const arr = JSON.parse(fs.readFileSync(fp, 'utf8'));
        const l = arr[arr.length - 1] || {};
        bcast('topic-activity', { topic: { id: e.name, name: topicNameOf(e.name) }, lastId: String(l.id || ''), lastRole: String(l.role || '') });
      }catch{}
    }
    topicSigs[e.name] = s;
  }
}
scanTopics();
setInterval(scanTopics, 1000);
'@
$c = $c.Replace($anchor, $block + [char]10 + $anchor)
[System.IO.File]::WriteAllText($p, $c, (New-Object System.Text.UTF8Encoding($false)))
Write-Output 'PATCHED'