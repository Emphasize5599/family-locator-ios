"""Shared offline gallery and one-at-a-time viewer for Amidst tours."""

import json


def gallery(out, captures, platform):
    data = json.dumps(captures).replace('</', '<\\/')
    page = '''<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>Family Locator UI tour</title>
<style>body{font:16px system-ui;margin:24px;background:#15181d;color:#eee}input,button,a{font:inherit}
a{color:#80bfff}input{padding:10px;width:min(90%,440px)}#grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:20px}figure{margin:16px 0}img{width:100%;max-width:420px;border-radius:16px}figcaption{padding:8px}button{padding:10px;margin:8px}#single{text-align:center}#single img{max-height:78vh;width:auto;max-width:95%}</style>
<h1>Family Locator UI tour</h1><p>Fictional demo data • native PLATFORM screens • Debug only</p>
<p><a href="index.html">Gallery</a> · <a href="viewer.html">One screen at a time</a></p>
<input id="search" aria-label="Filter screenshots" placeholder="Filter by screen, theme, or text size">
<div id="grid"></div><div id="single" hidden><button id="prev">← Previous</button><button id="next">Next →</button><h2 id="label"></h2><img id="screen" alt=""></div>
<script>const shots=CAPTURES;let filtered=shots,index=0;const viewing=location.pathname.endsWith('viewer.html');
const grid=document.querySelector('#grid'),single=document.querySelector('#single');
function render(){grid.replaceChildren();grid.hidden=viewing;single.hidden=!viewing;
if(viewing){const s=filtered[index];document.querySelector('#label').textContent=s?s.title:'No matching screens';document.querySelector('#screen').src=s?s.file:'';document.querySelector('#screen').alt=s?s.title:'';return;}
filtered.forEach(s=>{const f=document.createElement('figure'),a=document.createElement('a'),im=document.createElement('img'),c=document.createElement('figcaption');a.href='viewer.html#'+shots.indexOf(s);im.src=s.file;im.alt=s.title;im.loading='lazy';c.textContent=s.title;a.append(im);f.append(a,c);grid.append(f);});}
function step(n){if(filtered.length){index=(index+n+filtered.length)%filtered.length;render();}}
document.querySelector('#prev').onclick=()=>step(-1);document.querySelector('#next').onclick=()=>step(1);
document.onkeydown=e=>{if(e.target.tagName==='INPUT')return;if(e.key==='ArrowLeft')step(-1);if(e.key==='ArrowRight')step(1);};
document.querySelector('#search').oninput=e=>{filtered=shots.filter(s=>s.title.toLowerCase().includes(e.target.value.toLowerCase()));index=0;render();};
index=Math.min(Math.max(0,Number(location.hash.slice(1))||0),shots.length-1);render();</script></html>'''.replace('PLATFORM', platform).replace('CAPTURES', data)
    (out / 'index.html').write_text(page)
    (out / 'viewer.html').write_text(page)
