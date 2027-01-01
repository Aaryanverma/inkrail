import {call,linuxHost} from './bridge.js';
import {mountDesk} from './desk.js';
import {createLetterCounter,mountEditor} from './editor.js';
import {importMarkdown,importPlainText,exportMarkdown,exportPlainText,letterSheets,joinSheets} from './markdown.js';
import {exportRTF} from './rtf.js';
import {normalizeSeal} from './seal.js';
import {createLetterSaver,hasLetterContent,normalizePolaroids} from './polaroid.js';
import {interactiveLetterData,makeInteractiveLetter} from './interactive-letter.js';
import {base64Blob} from './letter-template.js';
import {encodeLetter,readerURL} from './share.js';
import {mountPanels,normalizeSettings,pageTitle} from './panels.js';
import {Keys} from './audio.js';
import {AmbientPlayer,ambientSounds} from './ambient.js';
import {mountLinuxWindow,windowAction} from './linux-window.js';

const $=id=>document.getElementById(id);
const buttons={};
const welcomed='A small room for your thoughts.\n\nNo feeds. No noise.\nJust the next sentence.\n\nMake yourself at home.';
const library=new Map(),dirty=new Map(),audio=new Keys(),countLetter=createLetterCounter();
const saveLetter=createLetterSaver(letter=>call('save',letter));
const sheetPositions=new Map();
let sheets=[],sheetIndex=0;
const state={id:null,settings:normalizeSettings(),focus:false,available:false,path:'',storageMessage:'',trashWarning:'',deleted:[],status:'Opening…',prefRevision:0,savedPrefRevision:0};
let pendingAction=Promise.resolve(),ready=false,closing=false,flushWork=null,timer=0,lastError='',signalDirty=null,formatMask=0;
const libraryActions=new Set(['new','select','setSeal','setPolaroids','rename','trash','restore','openCopy','import','changeStorage','locateStorage']);
const acceptedChanges=new Set();
const savedLabel=linuxHost?'Saved on this device':'Saved on this PC';
const page=()=>library.get(state.id);
function createPage(data={}){const now=new Date().toISOString();return {id:crypto.randomUUID().toUpperCase(),createdAt:now,modifiedAt:now,text:'',...data};}
function loadLibraryPage(p){
 if(p.polaroids){
  const photos=normalizePolaroids(p.polaroids,p.text.split('\f').length);
  if(photos.length)p.polaroids=photos;else delete p.polaroids;
 }
 if(p.seal && !hasLetterContent(p))delete p.seal;
 library.set(p.id,p);
}
function message(msg,title='Your writing'){if(!msg)return;const d=$('notice');$('notice-title').textContent=title;$('notice-text').textContent=msg;if(!d.open)d.showModal();}
$('notice-ok').onclick=()=>$('notice').close();
$('notice').addEventListener('close',()=>{if(!panel.isOpen())editor.focus()});
const desk=mountDesk($('desk'),{toggleNight:()=>{setPrefs({nightMode:!state.settings.nightMode});editor.focus()}});
const editor=mountEditor(desk.surface,{onChange(p,context,pasteCaret){
 if(!ready||!p?.id||p.id!==state.id)return;
 // Undo and redo can switch sheets or change their number. The editor's
 // checkpoints share a snapshot of the surrounding sheets while we type.
 if(context) {
  sheets=context.sheets.slice();
  sheetIndex=context.index;
  sheetPositions.set(state.id,sheetIndex);
 }
 sheets[sheetIndex]=p;
 // A pasted passage can introduce page breaks of its own.
 const target=p.text.includes('\f')?sheetIndex+p.text.split('\f').length-1:null;
 saveSheets({...page(),seal:p.seal},target,{pasteCaret});
},onMove:g=>desk.move(g),onSound:k=>{if(k!=='navigation'&&k!=='bell')desk.strike();if(state.settings.soundEnabled)audio.play(k,state.settings)},onFormat:n=>{formatMask=n;formatButtons();}});
const ambient=new AmbientPlayer(error=>{
 panel.setAmbientActive(ambient.active);
 reflectAmbient();
 if(error)message(error);
});
function reflectAmbient(){
 const toggle=buttons.toggleAmbient, playing=ambient.active;
 const [,name]=ambientSounds.find(([id])=>id===state.settings.ambientSound);
 toggle.title=(playing?'Stop ':'Play ')+name+' · Ctrl+Shift+J';
 toggle.setAttribute('aria-label',toggle.title);
 toggle.setAttribute('aria-pressed',String(playing));
 setIcon(toggle,playing?'stopAmbient':'playAmbient');
}
function toggleAmbient(){
 if(ambient.active||state.settings.ambientVolume)void ambient.toggle(state.settings);
 else if(!panel.isOpen()&&!$('notice').open)panel.showSettings('sound');
}
const panel=mountPanels($('panels'),{linuxHost,onSettings:setPrefs,onToggleAmbient:()=>ambient.toggle(state.settings),onPreviewSound:()=>audio.preview(state.settings),onStopSoundPreview:()=>audio.stopPreview(),onAction:panelAction,onNotice:message,onClose:()=>{audio.stopPreview();editor.focus();}});
function noticeError(e){message(e?.message||String(e))}
const icons={
 library:'<path d="M2 8.5 5 3h10l3 5.5V15H2Z"/><path d="M2 9h5l1 2h4l1-2h5"/>',
 new:'<path d="M10 3v14M3 10h14"/>',menu:'<circle cx="4" cy="10" r="1"/><circle cx="10" cy="10" r="1"/><circle cx="16" cy="10" r="1"/>',
 previousPage:'<path d="m12 5-5 5 5 5"/>',nextPage:'<path d="m8 5 5 5-5 5"/>',
 addPage:'<path d="M16 7V6l-4-4H4v16h5M12 2v4h4M11 14h7m-3.5-3.5v7"/>',
 removePage:'<path d="M16 7V6l-4-4H4v16h5M12 2v4h4M11 14h7"/>',
 sound:'<path d="M2 8h4l4-4v12l-4-4H2Z"/><path d="M13 6q4 4 0 8"/>',mute:'<path d="M2 8h4l4-4v12l-4-4H2Z"/><path d="m13 8 4 4m0-4-4 4"/>',
 ambient:'<path d="M7 14V5l10-2v9M7 8l10-2"/><ellipse cx="4.5" cy="14.5" rx="2.5" ry="2"/><ellipse cx="14.5" cy="12.5" rx="2.5" ry="2"/>',
 playAmbient:'<circle cx="10" cy="10" r="8"/><path d="M8 6v8l6-4Z" fill="currentColor" stroke="none"/>',
 stopAmbient:'<circle cx="10" cy="10" r="8"/><rect x="7" y="7" width="6" height="6" rx=".75" fill="currentColor" stroke="none"/>',
 export:'<path d="M6 7H4v10h12V7h-2M10 12V2m-3 3 3-3 3 3"/>',
 polaroids:'<rect x="3" y="2" width="14" height="16" rx="1.2"/><path d="M3 14h14M3 12l4-4 3 3 2-2 5 5"/><circle cx="13" cy="6" r="1.1"/>',
 seal:'<path d="m10 1.8 2.2 1.3 2.5.1 1.2 2.2 2 1.5-.4 2.5.4 2.5-2 1.6-1.2 2.2-2.5.1L10 17.2l-2.2-1.4-2.5-.1-1.2-2.2-2-1.6.4-2.5-.4-2.5 2-1.5 1.2-2.2 2.5-.1Z"/><circle cx="10" cy="9.5" r="4.5"/>',
 focus:'<path d="M3 7V3h4m6 0h4v4m0 6v4h-4m-6 0H3v-4"/>',
 moon:'<path d="M16.5 12.2A7.4 7.4 0 0 1 7.8 3.4a7.1 7.1 0 1 0 8.7 8.8Z"/>',
 sun:'<circle cx="10" cy="10" r="3.5"/><path d="M10 1v2m0 14v2M1 10h2m14 0h2M3.6 3.6l1.6 1.6m9.6 9.6 1.6 1.6M3.6 16.4l1.6-1.6m9.6-9.6 1.6-1.6"/>',
 settings:'<path d="M2 4h16M2 10h16M2 16h16"/><path d="M6 2v4m7 2v4m-5 2v4"/>',
};
const el=(name,cls,text)=>{const o=document.createElement(name);if(cls)o.className=cls;if(text)o.textContent=text;return o};
function setIcon(b,k){b.innerHTML='<svg viewBox="0 0 20 20" aria-hidden="true">'+icons[k]+'</svg>';}
function button(action,label,icon,extra=''){const b=el('button','s-btn '+extra);b.type='button';b.dataset.action=action;b.title=label;b.setAttribute('aria-label',label);if(icon)setIcon(b,icon);b.onclick=e=>{if(action==='menu'||action==='export')showMenu(e.currentTarget);else invoke(action)};if(['bold','italic','underline'].includes(action))b.onpointerdown=e=>e.preventDefault();buttons[action]=b;return b;}
let header=el('div','s-head'),count=el('span','s-count'),dot=el('span','s-dot'),date=el('span','s-date'),tools=el('div','s-tools'),foot=el('div','s-foot'),wc=el('span'),saveState=el('span');
header.append(button('library','Letter box · Ctrl+Shift+O','library'),button('new','New letter · Ctrl+N','new'),button('menu','File and writing menu · Alt+F','menu'),el('span','s-flex'),el('span','s-brand','INKRAIL'),count,dot);
tools.append(date,el('span','s-flex'));
for(const [name,title,k,tag] of [['bold','Bold','B','b'],['italic','Italic','I','i'],['underline','Underline','U','u']]){const b=button(name,title,null,'s-format');b.append(el(tag,'',k));b.title=title+' · Ctrl+'+k;tools.append(b);}
tools.append(el('span','s-divider'),button('sound','Mute mechanical sounds · Ctrl+Shift+M','sound'),
 button('ambient','Ambient sounds…','ambient'),button('toggleAmbient','Play ambient sound','playAmbient'),
 button('polaroids','Add Polaroid…','polaroids'),
 button('seal','Seal letter…','seal'),button('export','Export letter…','export'),button('focus','Enter Focus Mode · Ctrl+Shift+F','focus'),button('night','Night writing · Ctrl+Alt+L','moon'),button('settings','Make it yours · Ctrl+,','settings'));
buttons.ambient.setAttribute('aria-haspopup','dialog');
buttons.polaroids.setAttribute('aria-haspopup','dialog');
buttons.seal.setAttribute('aria-haspopup','dialog');
for(const b of [buttons.menu,buttons.export]){b.setAttribute('aria-haspopup','menu');b.setAttribute('aria-controls','commands');b.setAttribute('aria-expanded','false');}
const pagination=el('nav','s-pages'),pageNumber=el('span','s-page-number');
pagination.setAttribute('aria-label','Letter pages');
pageNumber.setAttribute('aria-live','polite');
pagination.append(button('previousPage','Previous page','previousPage'),pageNumber,button('nextPage','Next page','nextPage'),
 button('addPage','Add page · Ctrl+Enter','addPage','s-add-page'),button('removePage','Remove blank page','removePage'));
buttons.addPage.append(el('span','','Add page'));
foot.append(pagination,wc,el('span','','·'),saveState);desk.header.append(header);desk.controls.append(tools);desk.footer.append(foot);
function formatButtons(){for(const [k,b] of [['bold',1],['italic',2],['underline',4]])buttons[k]?.setAttribute('aria-pressed',String(!!(formatMask&b)));}
function dirtySignal(){const next=dirty.size>0;if(signalDirty!==next){signalDirty=next;void call('windowDirty',next).catch(()=>{})}}
function updateLibrary(){panel.setLibrary({pages:[...library.values()],selectedID:state.id,deleted:state.deleted,trashWarning:state.trashWarning});panel.setStorage({path:state.path,available:state.available,message:state.storageMessage});}
function status(){const p=page(),s=p?.text||'';if(status.last!==s){status.last=s;const {words,characters}=countLetter(s);wc.textContent=words===1?'1 word':words+' words';count.textContent=characters;count.setAttribute('aria-label',characters===1?'1 character':characters+' characters');}
 const number=`Page ${sheetIndex+1} of ${sheets.length}`;
 if(pageNumber.textContent!==number)pageNumber.textContent=number;
 buttons.previousPage.disabled=sheetIndex===0;
 buttons.nextPage.disabled=sheetIndex>=sheets.length-1;
 buttons.removePage.disabled=menu.querySelector('[data-command="removePage"]').disabled=!canRemoveSheet();
 const photosLabel=sheets[sheetIndex]?.polaroids?.length?'Edit Polaroids…':'Add Polaroid…';
 buttons.polaroids.title=photosLabel;buttons.polaroids.setAttribute('aria-label',photosLabel);
 menu.querySelector('[data-command="polaroids"]').firstElementChild.textContent=photosLabel;
 const sealed=Boolean(normalizeSeal(p?.seal)),label=sealed?'Edit seal…':'Seal letter…';
 buttons.seal.disabled=!hasLetterContent(p);buttons.seal.title=label;buttons.seal.setAttribute('aria-label',label);
 const item=menu.querySelector('[data-command="seal"]');item.disabled=buttons.seal.disabled;item.firstElementChild.textContent=label;
 menu.querySelector('[data-command="exportInteractive"]').disabled=buttons.seal.disabled;
 dot.classList.toggle('dirty',dirty.size>0);dot.title=state.status;saveState.textContent=state.status.toLowerCase();foot.classList.toggle('error',/failed|unavailable|not saved/i.test(state.status));
 if(p&&status.createdAt!==p.createdAt){status.createdAt=p.createdAt;date.textContent=new Date(p.createdAt).toLocaleDateString(undefined,{day:'numeric',month:'long',year:'numeric'}).toLocaleUpperCase();}dirtySignal();}
function applyAppearance(){const s=state.settings;desk.update({...s,focusMode:state.focus});editor.applySettings(s);panel.update(s);tools.classList.toggle('night',s.nightMode);for(const [k,ic,pressed,label] of [['sound',s.soundEnabled?'sound':'mute',s.soundEnabled,(s.soundEnabled?'Mute mechanical sounds':'Turn mechanical sounds on')+' · Ctrl+Shift+M'],['night',s.nightMode?'sun':'moon',s.nightMode,s.nightMode?'Day writing':'Night writing'],['focus','focus',state.focus,state.focus?'Exit Focus Mode':'Enter Focus Mode']]){const b=buttons[k];setIcon(b,ic);b.setAttribute('aria-pressed',String(pressed));b.setAttribute('aria-label',label);b.title=label;}formatButtons();}
function setPrefs(patch){
 if(closing)return;
 const old=state.settings;
 // Only explicit desk picks arrive here. Loading saved preferences and
 // repainting the desk must respect a stopped loop or a manual sound choice.
 const deskSound=patch.deskFinish==='fireplace'?'fire':patch.deskFinish==='rainyWindow'?'rain':null;
 if(deskSound)patch={...patch,ambientSound:deskSound};
 state.settings=normalizeSettings({...old,...patch});
 if(!state.settings.soundEnabled||old.typewriterSound!==state.settings.typewriterSound||!state.settings.soundVolume)audio.stop();
 if(deskSound)void ambient.play(state.settings);
 else if(old.ambientSound!==state.settings.ambientSound)ambient.stop();
 if(old.ambientSound!==state.settings.ambientSound)reflectAmbient();
 if(old.ambientVolume!==state.settings.ambientVolume)ambient.setVolume(state.settings.ambientVolume);
 // Adjusting the loop does not need to reflow the letter.
 if(Object.keys(patch).every(key=>key==='ambientSound'||key==='ambientVolume'))panel.update(state.settings);
 else applyAppearance();
 state.prefRevision++;schedule();
}
function select(id){if(!library.has(id))return false;state.id=id;showSheet(sheetPositions.get(id)??0);state.prefRevision++;updateLibrary();schedule();return true;}
function showSheet(index,options={}) {
 sheets=letterSheets(page());
 sheetIndex=Math.min(index,sheets.length-1);
 sheetPositions.set(state.id,sheetIndex);
 // Keep the whole letter's seal in the editor's undo checkpoints, even
 // when the last sheet (the only place it is drawn) is off screen.
 editor.load({...sheets[sheetIndex],seal:page().seal},{
  ...options,sheetContext:{sheets:sheets.slice(),index:sheetIndex},
  finalSheet:sheetIndex===sheets.length-1,
  otherWriting:sheets.some((sheet,i)=>i!==sheetIndex&&hasLetterContent(sheet))
 });
 status();
}
function saveSheets(letter,target,options) {
 const next=joinSheets(letter,sheets);
 next.modifiedAt=new Date().toISOString();
 library.set(next.id,next);
 if(target!=null)showSheet(target,options);
 mark(next);
}
function canRemoveSheet() {
 return sheets.length>1&&!hasLetterContent(sheets[sheetIndex]);
}
function changeSheet(name) {
 let index=sheetIndex;
 if(name==='previousPage'||name==='nextPage') {
  index+=name==='previousPage'?-1:1;
  if(!sheets[index])return false;
  showSheet(index,{sheetChange:'turn'});
 } else {
  if(name==='addPage')sheets.splice(++index,0,{text:''});
  else if(canRemoveSheet())sheets.splice(index,1);
  else return false;
  saveSheets(page(),index,{sheetChange:'edit'});
 }
 return true;
}
function mark(p){dirty.set(p.id,(dirty.get(p.id)||0)+1);state.status=state.available?'Saving…':'Not saved · export your writing';status();schedule();}
function schedule(){clearTimeout(timer);timer=setTimeout(()=>{void flush();},450);}
async function flush(){
 clearTimeout(timer);
 // The writer is shared by autosave, switching, relocation and close. A
 // successful write only clears the exact object that went to disk.
 if(!state.available){
  if(state.savedPrefRevision!==state.prefRevision){const revision=state.prefRevision;state.savedPrefRevision=revision;try{await call('settings',{preferences:state.settings,selectedID:state.id})}catch{state.storageMessage='Library or preferences unavailable. Export any unsaved writing before closing.';updateLibrary()}}
  status();return dirty.size===0;
 }
 while (flushWork || dirty.size || state.savedPrefRevision !== state.prefRevision) {
  if (!flushWork) flushWork = savePendingChanges().finally(() => { flushWork = null; status(); });
  if (!await flushWork) return false;
 }
 return true;
}
async function savePendingChanges() {
 const failures = new Map();
 let settingsError = '';
 while (true) {
  // Try each failed letter again on the next flush. A newer edit to a letter
  // that saved successfully can still be written during this flush.
  const ids = [...dirty.keys()].filter(id => !failures.has(id));
  if (!ids.length && (settingsError || state.prefRevision === state.savedPrefRevision)) break;
  for (const id of ids) {
   const letter = library.get(id);
   if (!letter) { dirty.delete(id); continue; }
   try {
    await saveLetter(letter);
    if (library.get(id) === letter) dirty.delete(id);
   } catch (error) {
    failures.set(id, error.message || String(error));
   }
  }
  if (!settingsError && state.prefRevision !== state.savedPrefRevision) {
   const revision = state.prefRevision;
   try {
    await call('settings', {preferences: state.settings, selectedID: state.id});
    state.savedPrefRevision = revision;
   } catch (error) {
    settingsError = error.message || String(error);
   }
  }
 }
 if (failures.size || settingsError) {
  state.status = 'Save failed · export your writing';
  const signature = JSON.stringify([[...failures], settingsError]);
  if (lastError !== signature) {
   lastError = signature;
   const details = [...failures].map(([id, error]) => {
    const letter = library.get(id);
    return `“${letter ? pageTitle(letter) : id}” — ${error}`;
   });
   if (settingsError) details.push(`Preferences — ${settingsError}`);
   message('Inkrail could not save changes. Your writing is still on the desk. Export a copy before closing.\n\n' + details.join('\n'));
  }
  return false;
 }
 state.status = savedLabel;
 lastError = '';
 return true;
}
function newLetter(data={}){const p=createPage(data);loadLibraryPage(p);select(p.id);mark(p);return p;}
async function checkTrash(){try{const r=await call('cleanup');state.trashWarning=(r.warnings||[]).join('\n');const gone=new Set(r.removedIDs||[]);if(gone.size)state.deleted=state.deleted.filter(p=>!gone.has(p.id));}catch(e){state.trashWarning=e.message;}updateLibrary();}
async function trashList(){await checkTrash();const r=await call('list',{trash:true});state.deleted=r.pages||[];state.trashWarning=[state.trashWarning,...(r.warnings||[])].filter(Boolean).join('\n');updateLibrary();}
async function action(name,id,value){
 switch(name){
 case 'library':updateLibrary();panel.showLibrary();return true;
 case 'settings':panel.showSettings();return true;
 case 'ambient':panel.showSettings('sound');return true;
 case 'toggleAmbient':toggleAmbient();return true;
 case 'updates':panel.showSettings('updates');return true;
 case 'appInfo':case 'checkForUpdates':case 'openReleases':return call(name);
 case 'rateAndReview':{
  const item=menu.querySelector('[data-command=rateAndReview]');
  item.disabled=true;
  try { await call(name); }
  catch(error) { message(error.message,'Rate and review Inkrail'); }
  finally { item.disabled=false; }
  return true;
 }
 case 'polaroids':panel.showPolaroids(page(),sheetIndex);return true;
 case 'setPolaroids':
  if(id!==state.id || value.index!==sheetIndex)return false;
  return editor.setPolaroids(value.polaroids);
 case 'seal':{const p=page();if(!hasLetterContent(p))return false;panel.showSeal(p);return true;}
 case 'setSeal':{
  const p=library.get(id);
  if(!p||p.id!==state.id)return false;
  const seal=normalizeSeal(value);
  if(value && (!seal || !hasLetterContent(p)))return false;
  const next={...p,modifiedAt:new Date().toISOString()};
  if(seal)next.seal=seal;else delete next.seal;
  library.set(id,next);
  if(seal&&sheetIndex!==sheets.length-1)showSheet(sheets.length-1,{sheetChange:'turn'});
  editor.setSeal(seal,true);mark(next);return true;
 }
 case 'previousPage':case 'nextPage':case 'addPage':case 'removePage':return changeSheet(name);
 case 'new':newLetter();await flush();return true;
 case 'select':await flush();return select(id);
 case 'versions':{
  if(!state.available)throw Error('Reconnect your library to see earlier versions.');
  await flush();
  if(dirty.has(id))throw Error('Save your writing before browsing earlier versions.');
  return call('versions',{id});
 }
 case 'openCopy':{
  if(!library.has(id)||value?.id?.toUpperCase()!==id.toUpperCase())throw Error('This version belongs to a different letter.');
  if(value.unavailablePhotoSheets?.length){
   const copy=await call('copyVersion',{id,versionKey:value.versionKey});
   loadLibraryPage(copy);
   select(copy.id);
  }else{
   const {text,formatting,privateTitle,seal,polaroids}=value;
   newLetter({text,formatting,privateTitle,seal,polaroids});
  }
  await flush();
  return true;
 }
 case 'save':return flush();
 case 'import':{const result=await call('import');if(!result)return false;newLetter(result.markdown?importMarkdown(result.text):importPlainText(result.text));await flush();return true;}
 case 'exportPDF':case 'exportTextPDF':return exportPDF(name==='exportTextPDF');
 case 'exportRTF':{
  const p=page();
  if(!p)return false;
  return call('export',{text:exportRTF(p,state.settings),body:p.text,markdown:false,rtf:true});
 }
 case 'makeReaderLink':case 'makeQRCard': {
  const letter=page();
  if(!hasLetterContent(letter)||id!==letter.id)return false;
  const data=interactiveLetterData(letter,state.settings,value.seal,value.effect,value.fanPhotos);
  const fragment=await encodeLetter(data,value.password);
  if(name==='makeReaderLink')return fragment;
  const {makeQRCard}=await import('./qr-card.js');
  return makeQRCard(fragment,{...data.settings.seal,emblemPNG:data.emblemPNG});
 }
 // Both desktop hosts deny web clipboard permission and downloads. Only send
 // the finished link or data file across the native bridge, never the password.
 case 'copyReaderLink':return call(name,value);
 case 'saveQRCard':return call(name,await base64Blob(value));
 case 'saveReaderFile':{
  if(!await call(name,'inkrail:'+value))return false;
  try { await call('copyReaderLink',readerURL); }
  catch { throw Error('File saved. Send it with this reader address: '+readerURL); }
  return true;
 }
 case 'exportInteractive': {
  const letter = page();
  if (!hasLetterContent(letter) || (id && id !== letter.id)) return false;
  if (!id) {
   panel.showSeal(letter, true);
   return true;
  }
  const html = await makeInteractiveLetter(letter, state.settings, value.seal, value.password, value.effect, value.fanPhotos);
  return call('exportInteractive', {html});
 }
 case 'export':case 'exportMarkdown':{const p=page();if(!p)return false;const md=name==='exportMarkdown';return call('export',{text:md?exportMarkdown(p):exportPlainText(p),body:p.text,markdown:md});}
 case 'rename':{
  const p=library.get(id);if(!p)throw Error('The letter is no longer in the library.');
  const next={...p},title=(value||'').split(/[\r\n\u0085\u2028\u2029\v\f]+/u).join(' ').trim();
  if(title)next.privateTitle=title;else delete next.privateTitle;
  library.set(id,next);mark(next);
  await flush();
  if(dirty.has(id))throw Error('The title was not saved.');
  updateLibrary();return true;
 }
 case 'trash':{if(!await flush())throw Error('Save the current writing before moving a letter.');await call('trash',{id});library.delete(id);dirty.delete(id);if(id===state.id){if(library.size)select([...library.values()].sort((a,b)=>Date.parse(b.modifiedAt)-Date.parse(a.modifiedAt))[0].id);else newLetter();}await flush();updateLibrary();return true;}
 case 'restore':{
  await checkTrash();
  const openID=[...library.keys()].find(key=>key.toLowerCase()===id.toLowerCase());
  if(dirty.has(openID))throw Error('This letter has unsaved edits. Export those edits first, then reopen Inkrail to restore the other copy from Recently Deleted.');
  // Install exactly the version the host restored, including fresh undo
  // history for a letter moved to trash outside this session.
  const restored=await call('restore',{id,replacingOpenLetter:openID!==undefined});
  const key=openID??restored.id;
  loadLibraryPage({...restored,id:key});
  if(restored.unavailablePhotoSheets?.length) message('The letter was restored with spaces reserved for unavailable photos. Reopen Inkrail after your photos sync.');
  if(state.id===key)showSheet(sheetIndex);
  await trashList();
  return true;
 }
 case 'listTrash':await trashList();return true;
 case 'revealStorage':await call('revealStorage');return true;
 case 'locateStorage':{
  if(state.available||closing)return false;
  const result=await call('locateStorage',[...dirty.keys()]);
  if(!result)return false;
  // The offline desk can contain several new drafts and a blank placeholder.
  for(const id of library.keys())if(!dirty.has(id))library.delete(id);
  for(const p of result.pages)loadLibraryPage(p);
  state.path=result.path;state.available=true;state.status=savedLabel;
  if(!library.size)newLetter();
  else if(!library.has(state.id))select(library.keys().next().value);
  const saved=await flush();
  state.storageMessage=[saved?'Your library is open. Letters now save here.':'Some writing could not be saved. Export a copy before closing.',...result.warnings].join('\n\n');
  await checkTrash();
  return true;
 }
 case 'changeStorage':{if(!await flush())throw Error('Could not save pending writing. Export a copy before changing folders.');await checkTrash();if(closing)return false;const path=await call('changeStorage');if(!path)return false;const old=state.path;state.path=path;state.storageMessage='Letters now save here. Your previous copy remains at '+old+'.';updateLibrary();return true;}
 case 'bold':case 'italic':case 'underline':case 'clearFormatting':editor.command(name);return true;
 case 'focus':
  state.focus=!state.focus;
  if(state.focus)ambient.stop();
  applyAppearance();
  return true;
 case 'night':setPrefs({nightMode:!state.settings.nightMode});return true;
 case 'sound':setPrefs({soundEnabled:!state.settings.soundEnabled});return true;
 case 'fullscreen':if(linuxHost)await windowAction('fullscreen');return true;
 case 'about':message('Inkrail for '+(linuxHost?'Linux':'Windows')+'\nPaper, ink, and a little room to write.\n\nMade with ❤ by Aaryan Verma.\nOpen source · MIT license.\n\nHEIC support by libheif-js, libheif and libde265 (LGPL v3).');return true;
 }
 return false;
}
async function exportPDF(textOnly) {
 if (!page() || !await call('beginPdfExport')) return false;
 let root;
 let finished = false;
 try {
  const letter = page();
  const content = letterSheets(letter).map(sheet => {
   const writing = el('div', 'ink-print-writing');
   writing.append(editor.printContent({textOnly, sheet}));
   return writing;
  });
  const paper = await desk.printPaper({textOnly, snapshotRasterLayers:linuxHost});
  root = el('div');
  root.id = 'letter-print';
  root.style.width = paper.width + 'px';
  root.style.setProperty('--sheet-height', paper.height + 'px');
  if (!textOnly) root.append(paper.substrate, paper.ornaments);
  for (const writing of content) root.append(writing);
  document.body.append(root);
  // Lay out the snapshot so fonts first used offscreen are loaded before printing.
  root.getBoundingClientRect();
  await document.fonts.ready;
  await Promise.all(Array.from(root.querySelectorAll('.ink-seal-emblem, .ink-polaroid img'), image=>image.decode()));
  const saved = await call('exportPDF', {body: letter.text, width: paper.width, height: paper.height, textOnly});
  finished = true; // The file was installed or the user canceled Save As.
  return saved;
 } finally {
  root?.remove();
  await call('endPdfExport', finished);
 }
}
function trackChange(name,work) {
 if(!libraryActions.has(name))return work;
 acceptedChanges.add(work);
 return work.finally(()=>acceptedChanges.delete(work));
}
function panelAction(name,id,value) {
 if(!ready||closing)return false;
 return trackChange(name,action(name,id,value));
}
function invoke(name){
 if(!ready||closing)return;
 // Saving must not swallow the next writing command or steal a newer caret.
 // Modal file actions are serialized, while editing controls stay responsive.
 if(name==='save'){void flush();return;}
 const run=()=>{
  // An accepted letter change may still be queued when close arrives. Only
  // start a file/folder picker while the writer is available to choose.
  if(closing&&(!libraryActions.has(name)||name==='import'||name==='changeStorage'))return false;
  return action(name);
 };
 const immediate=['bold','italic','underline','clearFormatting','focus','night','sound','ambient','toggleAmbient','previousPage','nextPage','addPage','removePage'].includes(name);
 const work=immediate?run():pendingAction.then(run,run);
 const done=trackChange(name,work).catch(noticeError).finally(()=>{
  if(!closing&&!panel.isOpen()&&!$('notice').open)editor.focus();
 });
 if(!immediate)pendingAction=done;
}
const menu=$('commands');
const commands=[
 ['new','New letter','Ctrl+N'],['addPage','Add page','Ctrl+Enter'],['removePage','Remove blank page',''],
 ['import','Import text or Markdown…','Ctrl+O'],['save','Save now','Ctrl+S'],
 ['polaroids','Add Polaroid…',''],
 ['seal','Seal letter…',''],['exportInteractive','Export Interactive Letter',''],['exportPDF','Export Letter as PDF…',''],
 ['exportTextPDF','Export Text-Only PDF…',''],['exportRTF','Export Rich Text (RTF)…',''],
 ['exportMarkdown','Export Markdown…',''],['export','Export text…','Ctrl+Shift+E'],null,
 ['library','Letter box','Ctrl+Shift+O'],['settings','Make it yours…','Ctrl+,'],
 ['clearFormatting','Clear inline formatting','Ctrl+\\'],['revealStorage','Show local files',''],
 ...(linuxHost?[['fullscreen','Full screen','F11']]:[]),null,['updates','Updates…',''],
 ...(linuxHost?[]:[['rateAndReview','Rate and review Inkrail…','']]),['about','About Inkrail','']
];
for(const entry of commands){if(!entry){menu.append(el('hr'));continue}const [id,label,key]=entry,b=el('button');b.type='button';b.role='menuitem';b.dataset.command=id;b.append(el('span','',label),el('small','',key));b.onclick=()=>{hideMenu();invoke(id)};menu.append(b);}
if(linuxHost)mountLinuxWindow(header,menu.querySelector('[data-command="fullscreen"]'));
let menuAnchor=null;
function hideMenu(){menu.hidden=true;menuAnchor?.setAttribute('aria-expanded','false');menuAnchor=null;}
function showMenu(anchor){
 const wasOpen=menuAnchor===anchor;hideMenu();
 if(wasOpen){editor.focus();return;}
 const exportsOnly=anchor===buttons.export;
 menu.setAttribute('aria-label',exportsOnly?'Export letter':'File and writing commands');
 for(const item of menu.children)item.hidden=exportsOnly&&!item.dataset.command?.startsWith('export');
 menuAnchor=anchor;anchor.setAttribute('aria-expanded','true');menu.hidden=false;
 const r=anchor.getBoundingClientRect();
 menu.style.left=Math.max(4,Math.min(innerWidth-menu.offsetWidth-4,r.left))+'px';
 menu.style.top=(r.bottom+menu.offsetHeight+4<=innerHeight?r.bottom+2:Math.max(4,r.top-menu.offsetHeight-2))+'px';
 menu.querySelector('button:not([hidden]):enabled').focus();
}
window.addEventListener('pointerdown',e=>{
 if(!menu.hidden&&!menu.contains(e.target)&&![buttons.menu,buttons.export].some(b=>b.contains(e.target)))hideMenu();
});
window.addEventListener('keydown',e=>{if(!ready||e.isComposing||e.key==='Process')return;
 if(e.key==='F5'||e.ctrlKey&&!e.altKey&&['r','p','l'].includes(e.key.toLowerCase())){e.preventDefault();return;}
 if(!menu.hidden){
  if(e.key==='Escape'||e.key==='Tab'){
   // Let the browser move forward or backward from the opener on Tab.
   if(e.key==='Escape')e.preventDefault();
   const anchor=menuAnchor;
   hideMenu();
   anchor.focus();
  }else if(e.key==='ArrowDown'||e.key==='ArrowUp'){
   e.preventDefault();
   const list=[...menu.querySelectorAll('button:not([hidden]):enabled')];
   list[(list.indexOf(document.activeElement)+list.length+(e.key==='ArrowDown'?1:-1))%list.length].focus();
  }
  return;
 }
 if(e.ctrlKey&&e.shiftKey&&!e.altKey&&!e.metaKey&&e.key.toLowerCase()==='j'){
  e.preventDefault();e.stopPropagation();
  if(!e.repeat&&!closing)toggleAmbient();
  return;
 }
 if(panel.isOpen()||$('notice').open)return;
 const k=e.key.toLowerCase();let cmd;if(e.altKey&&!e.ctrlKey&&k==='f'){e.preventDefault();showMenu(buttons.menu);return}
 if(e.ctrlKey&&!e.metaKey){if(e.altKey){if(k==='l'&&!e.getModifierState('AltGraph'))cmd='night'}else if(e.shiftKey)cmd=({o:'library',e:'export',m:'sound',f:'focus'})[k];else cmd=({o:'import',n:'new',enter:'addPage',s:'save',',':'settings','\\':'clearFormatting'})[k];}
 if(cmd){e.preventDefault();e.stopPropagation();if(!e.repeat)invoke(cmd)}
},true);
window.addEventListener('blur',()=>{if(ready)void flush();});
window.addEventListener('inkrail-flush',()=>{if(ready)void flush();});
window.addEventListener('inkrail-close-request',async()=>{
 if(closing)return;
 closing=true;
 try {
  const changes=await Promise.allSettled(acceptedChanges);
  const saved=await flush();
  await call(saved&&changes.every(change=>change.status==='fulfilled')?'windowClosed':'windowCloseFailed').catch(()=>{});
 } finally {closing=false;}
});
async function boot(){const data=await call('boot');state.settings=normalizeSettings(data.settings?.preferences);state.available=data.available;state.path=data.path||'';state.trashWarning=data.trashWarning||'';state.status=data.available?savedLabel:'Storage unavailable · export your writing';
 for(const p of data.pages||[])loadLibraryPage(p);ready=true;applyAppearance();reflectAmbient();
 if(library.size){select(library.has(data.settings?.selectedID)?data.settings.selectedID:library.keys().next().value)}else if(state.available){newLetter({text:welcomed});await flush();}else{const p=createPage();library.set(p.id,p);select(p.id);}
 updateLibrary();$('boot-message').hidden=true;editor.focus();await call('windowReady');document.documentElement.dataset.ready='true';
 if(data.error||data.warnings?.length){state.storageMessage=data.error||'';updateLibrary();message([data.error?'Your library could not be opened. You can still write and export. Use Locate Library in Storage settings to reconnect.\n'+data.error:'',...(data.warnings||[])].filter(Boolean).join('\n\n'));}
 setInterval(()=>{if(dirty.size||state.available&&state.prefRevision!==state.savedPrefRevision)void flush();},2000);
 setInterval(()=>{if(state.available)void checkTrash()},3600000);
}
boot().catch(e=>{ready=false;$('boot-message').textContent='The desk could not open. '+(e.message||e);});
