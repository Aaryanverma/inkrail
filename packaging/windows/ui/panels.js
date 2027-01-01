import {canonicalSound, soundProfiles} from './sound-profiles.js';
import {ambientSounds} from './ambient.js';
import {defaults} from './defaults.js';
import {isHandwriting, usesWornInk} from './handwriting.js';
import {typefaces} from './writing-fonts.js';
import {canFanPhotos, letterEffects} from './interactive-letter.js';
import {readerURL, safeLength, maxLength} from './share.js';
import {makeDeskSample, mountDeskPreview} from './desk.js';
import {styleWritingPreview,inkImpression,styleInkStrike} from './editor.js';
import {defaultSeal, drawSeal, limitSealText, normalizeSeal, readEmblem, sealColors, sealShapes, sealTextLimit} from './seal.js';
import {maximumCount, maximumCaptionLength, normalizePolaroids} from './polaroid.js';
import {drawPolaroid, polaroidRows, readPolaroid} from './polaroid-view.js';

// Settings and letter box. Persisted keys and enum identifiers match InkrailCore.
const titled = values => values.map(([id,label,detail]) => ({id,label,detail}));
export const choices = Object.freeze({
  paper: titled([['ivory','Ivory','#eeecd9'],['cream','Cream','#e5d7b7'],['white','White','#f3f1e9']]),
  paperStartPosition: titled([['top','Top'],['bottom','Bottom']]),
  paperMotion: titled([['sheet','Sheet'],['roll','Paper roll']]),
  paperTexture: titled([['classic','Classic','The original fine grain'],['smooth','Smooth','A clean, even surface'],['laid','Laid','Fine lines in the paper'],['cotton','Cotton','Soft, irregular fibres']]),
  marginStyle: titled([['none','None'],['botanical','Botanical'],['ledger','Ledger'],['artDeco','Art Deco'],['celestial','Celestial']]),
  paperEmbossing: titled([['none','None','Unmarked paper'],['botanical','Botanical','A quiet botanical impression'],['monogram','Monogram','A small Inkrail imprint'],['sunburst','Sunburst','A subtle radiating seal'],['makerMark','Maker’s mark','The carriage initials pressed into paper']]),
  capsule: titled([['porcelain','Porcelain','#e5e2d6'],['sage','Sage','#86977c'],['cobalt','Cobalt','#3d609c'],['terracotta','Terracotta','#ad6548'],['graphite','Graphite','#454c4a']]),
  rail: titled([['steel','Steel'],['brass','Brass'],['charcoal','Charcoal']]),
  ribbon: titled([['carbon','Carbon','#292b26'],['midnight','Midnight','#213d57'],['oxblood','Oxblood','#591f24']]),
  writingFont: titled(Object.entries(typefaces).map(([id,font]) =>
    [id, font.label ?? font.family, isHandwriting(id) ? 'Handwriting' : undefined])),
  deskFinish: titled([['charcoal','Charcoal','The original quiet desk'],['walnut','Walnut','Warm, understated wood grain'],
    ['felt','Felt','A soft, muted green surface'],['linen','Linen','A fine, dark woven texture'],
    ['oak','Honey Oak','Warm honey wood with flowing grain'],['leather','Leather','Warm brown leather with a fine natural grain'],
    ['fireplace','Fireplace','Flames over logs · Plays Fire'],['rainyWindow','Rainy window','Raindrops on glass · Plays Rain']]),
  deskAccent: titled([['none','None','Leave the desk clear'],['sprig','Botanical sprig','A small branch beside the paper'],
    ['paperclip','Paperclip','A quiet brass detail'],['envelope','Envelope','A letter waiting at the edge'],
    ['brassLamps','Paired bronze lamps','Two bronze shades with warm light along the paper'],
    ['linenLamps','Paired linen lamps','Two softly lit linen shades beside the page']]),
  typewriterSound: titled(soundProfiles),
  ambientSound: titled(ambientSounds),
  mechanismStyle: titled([['classic','Classic','The original capsule'],['brushedSteel','Brushed Steel','Satin metal · fine ribs'],['champagne','Champagne','Soft gold · Art Deco'],['walnut','Walnut','Wood grain · brass'],['porcelain','Porcelain','Ivory glaze · sage'],['midnight','Midnight','Graphite · gold inlay'],['roseQuartz','Rose Quartz','Blush stone · pearl veins'],['seaGlass','Sea Glass','Frosted teal · silver'],['lavender','Lavender','Lilac enamel · soft shine'],['racingGreen','Racing Green','Deep green · ivory stripes'],['copper','Copper','Hammered metal · patina'],['wildflower','Wildflower','Cream enamel · tiny blooms']]),
});
export {defaults};
const bounds = {textureStrength:[0,1], embossingDepth:[0,1], fontSize:[15,28], inkStrength:[.35,1], inkBuildup:[0,1], soundVolume:[0,1], ambientVolume:[0,1], lampIntensity:[.25,1], lampWarmth:[0,1]};
export function normalizeSettings(source = {}) {
  return Object.fromEntries(Object.entries(defaults).map(([key, fallback]) => {
    const value = source?.[key];
    if (key === 'marginStyle' && value == null && source?.garden === true) return [key, 'botanical'];
    if (key === 'typewriterSound') return [key, canonicalSound(value)];
    if (key === 'ambientSound' && value === 'night') return [key, 'quiet-night'];
    if (key === 'ambientSound' && value === 'bonfire') return [key, 'fire'];
    if (choices[key]) return [key, choices[key].some(x => x.id === value) ? value : fallback];
    if (bounds[key]) return [key, Number.isFinite(value) ? Math.min(bounds[key][1], Math.max(bounds[key][0], value)) : fallback];
    return [key, typeof value === typeof fallback ? value : fallback];
  }));
}
const graphemes = new Intl.Segmenter(undefined, {granularity:'grapheme'});
function prefix(text, count) {
  let i=0;
  for (const item of graphemes.segment(text)) if (i++ === count) return text.slice(0,item.index);
  return text;
}
const firstLine = text => (text ?? '').split(/[\r\n\u0085\u2028\u2029\v\f]+/u).map(x=>x.trim()).find(Boolean) || 'Untitled letter';
export const pageTitle = page => page.privateTitle?.trim() || prefix(firstLine(page.text),64);
export function pagePreview(page) {
  const text = page.text ?? '';
  const terminals = /(?:(?<!\b(?:Mr|Mrs|Ms|Dr|Prof|Sr|Jr|\p{L}\.\p{L}))\.(?=[\s\p{Pe}\p{Pf}"']|$)|(?=[^.])\p{Sentence_Terminal})\p{Sentence_Terminal}*[\p{Pe}\p{Pf}"']*/giu;
  let ends = 0, stop = text.length;
  for (const match of text.matchAll(terminals)) {
    if (++ends === 2) { stop = match.index + match[0].length; break; }
  }
  let result = text.slice(0,stop).trim().replace(/\s+/gu,' ');
  if (!result) {
    const photos=normalizePolaroids(page.polaroids);
    if (!photos.length) return '';
    const caption=photos.find(photo=>photo.caption)?.caption;
    return (photos.length===1?'1 Polaroid':photos.length+' Polaroids')+(caption?' · '+caption:'');
  }
  result = prefix(result,ends ? 240 : 140).trimEnd();
  return result.replace(/\.+$/u,'') + '...';
}
const modified = page => typeof page.modifiedAt==='number' ? new Date(978307200000 + page.modifiedAt*1000) : new Date(page.modifiedAt);
const idOf = page => String(page.id);
export function letterGroups(pages, query = '', locale) {
  const key = query.toLocaleLowerCase(locale);
  const month = new Intl.DateTimeFormat(locale,{month:'long',year:'numeric'});
  const groups = new Map();
  const ordered = [...pages].sort((a,b)=>(+modified(b)||0)-(+modified(a)||0));
  for (const page of ordered) {
    if (key && !page.privateTitle?.toLocaleLowerCase(locale).includes(key) && !(page.text ?? '').toLocaleLowerCase(locale).includes(key)
        && !normalizePolaroids(page.polaroids).some(photo=>photo.caption.toLocaleLowerCase(locale).includes(key))) continue;
    const d = modified(page);
    const dateKey = Number.isFinite(+d) ? d.getFullYear()+'-'+d.getMonth() : 'unknown';
    if (!groups.has(dateKey)) groups.set(dateKey,{month:Number.isFinite(+d)? month.format(d).toLocaleUpperCase(locale) : 'DATE UNAVAILABLE',pages:[]});
    groups.get(dateKey).pages.push(page);
  }
  return [...groups.values()];
}
const tabs = ['Paper','Type','Machine','Desk','Sound','Light','Storage','Updates'];
const preferredRail = {brushedSteel:'steel',champagne:'brass',walnut:'brass',porcelain:'charcoal',midnight:'charcoal',roseQuartz:'brass',seaGlass:'steel',lavender:'steel',racingGreen:'brass',copper:'charcoal',wildflower:'brass'};
const labelFor = (key,id) => choices[key].find(x=>x.id===id)?.label ?? '';
const el = (tag, cls='', text) => {
  const node=document.createElement(tag);
  if (cls) node.className=cls;
  if (text!=null) node.textContent=text;
  return node;
};
function append(node,...children) { node.append(...children.filter(Boolean)); return node; }
function button(text, action, cls='ip-plain') {
  const node=el('button',cls,text);
  node.type='button';
  node.addEventListener('click',action);
  return node;
}
function icon(name) {
  const ns='http://www.w3.org/2000/svg';
  const svg=document.createElementNS(ns,'svg');
  svg.classList.add('ip-glyph');
  svg.setAttribute('viewBox','0 0 24 24'); svg.setAttribute('aria-hidden','true');
  const path=document.createElementNS(ns,'path');
  path.setAttribute('d', {
    search:'M15.5 15.5 21 21M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0Z',
    trash:'M4 7h16m-10 4v6m4-6v6M6 7l1 13h10l1-13m-9 0V4h6v3',
    edit:'M4 20h3l12-12-3-3L4 17v3Zm10-13 3 3',
    history:'M3 4v6h6M3 10a9 9 0 1 1 1 7M12 7v5l3 2',
    clear:'M5 5l14 14m0-14L5 19',
    photo:'M4 2h16v20H4Zm0 15h16M4 14l5-5 4 4 2-2 5 5M17 7a1.5 1.5 0 1 1-3 0 1.5 1.5 0 0 1 3 0Z',
    play:'M8 5v14l11-7Z',
    stop:'M6 6h12v12H6Z',
  }[name]);
  svg.append(path); return svg;
}
function iconButton(name,label,action) {
  const b=button('',action,'ip-plain ip-icon');
  b.title=label; b.setAttribute('aria-label',label); b.append(icon(name)); return b;
}
const note = text => el('p','ip-note',text);
function card(title, subtitle,...body) {
  return append(el('section','ip-card'), append(el('div','ip-card-title'),el('h3','',title),subtitle&&note(subtitle)),el('hr'),...body);
}
function row(left, right) { return append(el('div','ip-row'),left,right); }
function updatesCard(onAction) {
  const installed=el('strong','ip-update-version','…');
  const status=el('p','ip-update-status','Reading installed version…');
  status.setAttribute('role','status');
  const detail=note('');
  const check=button('Check for Updates',checkForUpdates,'ip-emphasis');
  const visit=button('View Releases on GitHub',openReleases);
  check.hidden=visit.hidden=true;
  const actions=append(el('div','ip-update-actions'),check,visit);

  async function loadVersion() {
    try {
      const {version,store}=await onAction('appInfo');
      installed.textContent=version||'Unavailable';
      if (store) {
        status.textContent='Microsoft Store manages updates for this copy of Inkrail.';
        visit.textContent='Open Microsoft Store';
        visit.className='ip-emphasis';
        visit.hidden=false;
      } else {
        status.textContent=version?'':'Inkrail couldn’t read the installed version.';
        detail.textContent='Inkrail contacts GitHub only when you check for updates. The check sends no letters or settings. You choose whether to download and install a new version.';
        check.hidden=!version;
        visit.hidden=!!version;
      }
    } catch (error) {
      installed.textContent='Unavailable';
      status.textContent=error.message;
      visit.textContent='View Releases';
      visit.hidden=false;
    }
  }
  async function checkForUpdates() {
    check.disabled=true;
    visit.hidden=true;
    status.textContent='Checking for updates…';
    try {
      const {latest,available}=await onAction('checkForUpdates');
      status.textContent=available?'Inkrail '+latest+' is available.':'Inkrail is up to date.';
      check.textContent='Check for Updates';
      visit.hidden=!available;
      visit.textContent='View Release on GitHub';
    } catch (error) {
      status.textContent=error.message;
      check.textContent='Try Again';
      visit.textContent='View Releases on GitHub';
      visit.hidden=false;
    } finally { check.disabled=false; }
  }
  async function openReleases() {
    check.disabled=visit.disabled=true;
    try { await onAction('openReleases'); }
    catch (error) { status.textContent=error.message; }
    finally { check.disabled=visit.disabled=false; }
  }
  loadVersion();
  return card('Inkrail updates',null,
    append(el('div'),row(el('span','','Installed version'),installed),status),actions,detail);
}
function drawTypePreview(node,prefs) {
  styleWritingPreview(node,prefs);
  node.style.setProperty('--preview-paper', choices.paper.find(x=>x.id===prefs.paper)?.detail);
  const sample=el('span','ip-sample');
  const text=isHandwriting(prefs.writingFont) ? 'Dear June,\nI still have your letter.' :
    'Some keys leave more ink.\nA few letters linger on the page.';
  if (usesWornInk(prefs)) {
    for (const {segment,index} of graphemes.segment(text)) {
      if(!/^[!-~]$/.test(segment)){sample.append(document.createTextNode(segment));continue;}
      const letter=el('span','ip-ink-impression',segment);
      styleInkStrike(letter,inkImpression(index,text.charCodeAt(index),prefs.inkBuildup,prefs.fontSize));
      sample.append(letter);
    }
  } else sample.textContent=text;
  node.replaceChildren(sample);
}

export function mountPanels(root, callbacks = {}) {
  let prefs = normalizeSettings();
  let ambientActive=false;
  let library = {pages:[],deleted:[],selectedID:null,trashWarning:''};
  let storage = {path:'',available:true,message:''};
  // A check can finish after the user switches tabs or returns to writing.
  // Reuse this card so only its own controls receive the result.
  let updates;
  let kind=null, tab='paper', showDeleted=false, query='', activeBefore=null, revision=0;
  let busy=false, returnFromSub=null;
  const dialog=el('dialog','ip-dialog');
  const sub=el('dialog','ip-dialog ip-subdialog');
  const headingId='ip-dialog-heading', subheadingId='ip-subdialog-heading';
  dialog.setAttribute('aria-labelledby',headingId);
  sub.setAttribute('aria-labelledby',subheadingId);
  dialog.setAttribute('aria-modal','true'); sub.setAttribute('aria-modal','true');
  root.append(dialog,sub);
  let body,errorBox,nav,footer,libraryList,visibleShape='', searchInput, warningBox, bottom, previews=[];
  const libraryBusyButtons=new Set();

  function report(error) {
    if (!errorBox || !dialog.open) return;
    errorBox.textContent=error instanceof Error ? error.message : String(error);
    errorBox.hidden=false;
  }
  function clearError() { if (errorBox) errorBox.hidden=true; }
  function changeSettings(patch) {
    update({...prefs,...patch});
    try { Promise.resolve(callbacks.onSettings?.(patch)).catch(report); }
    catch(error) { report(error); }
  }
  function stopAudio() { callbacks.onStopSoundPreview?.(); }
  function close() {
    // Keep the editor inaccessible until a library operation has installed
    // its result. Typing in the old buffer during restore could lose edits.
    if (!dialog.open || busy) return false;
    if (sub.open) { sub.close(); return true; }
    const previous=kind;
    if (kind==='settings') {stopAudio(); cleanupPreviews();}
    kind=null; revision++; busy=false; dialog.close();
    if (previous==='seal'||previous==='polaroids') {
      dialog.querySelector('form').reset();
      dialog.replaceChildren();
      errorBox=null;
    }
    activeBefore?.focus?.({preventScroll:true});
    activeBefore=null;
    callbacks.onClose?.(previous);
    return true;
  }
  function open(type, page, forExport = false) {
    if (!dialog.open) activeBefore=document.activeElement;
    if (sub.open) sub.close();
    if (kind==='settings' && type!=='settings') {stopAudio(); cleanupPreviews();}
    kind=type; revision++; busy=false;
    dialog.classList.toggle('ip-library',type==='library');
    dialog.classList.toggle('ip-seal-dialog',type==='seal');
    dialog.classList.toggle('ip-polaroid-dialog',type==='polaroids');
    if (type==='settings') buildSettings();
    else if (type==='seal') buildSeal(page, forExport);
    else if (type==='polaroids') buildPolaroids(page);
    else { showDeleted=false; query=''; buildLibrary(); }
    if (!dialog.open) dialog.showModal();
    if (type==='settings') previews.forEach(hydratePreview);
    if (type==='library') searchInput.focus({preventScroll:true});
    else if (type==='polaroids') dialog.querySelector('input[type=text]:enabled, .ip-photo-choose:not([hidden]):enabled, .ip-confirm-actions button').focus();
    else if (type==='seal') {
      const inscription=dialog.querySelector('input[type=text]');
      if (inscription.disabled) dialog.querySelector('.ip-seal-pick').focus();
      else inscription.select();
    }
    else nav.querySelector('[aria-selected="true"]').focus({preventScroll:true});
  }
  dialog.addEventListener('cancel',ev=>{ ev.preventDefault(); close(); });
  sub.addEventListener('cancel',ev=>{ ev.preventDefault(); if (!busy) sub.close(); });
  sub.addEventListener('close',()=>{
    if (sub.open) return;
    sub.replaceChildren();
    if (!returnFromSub) return;
    const {page,action}=returnFromSub;returnFromSub=null;
    if (kind!=='library'||!dialog.open) return;
    const controls=[...libraryList.querySelectorAll('button[data-page]')];
    const target=controls.find(node=>node.dataset.page===page&&node.dataset.rowAction===action) ||
      controls.find(node=>node.dataset.rowAction===(showDeleted?'restore':'select')) || searchInput;
    target?.focus({preventScroll:true});
  });
  for (const d of [dialog,sub]) {
    let pressedOutside=false;
    function outside(e) {
      const r=d.getBoundingClientRect();
      return e.target===d && (e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom);
    }
    d.addEventListener('pointerdown',e=>{pressedOutside=outside(e);});
    d.addEventListener('pointercancel',()=>{pressedOutside=false;});
    d.addEventListener('click',e=>{
      if (pressedOutside && outside(e)) d===sub ? (!busy && sub.close()) : close();
      pressedOutside=false;
    });
  }
  function addError(parent) {
    errorBox=el('p','ip-error');
    errorBox.setAttribute('role','alert'); errorBox.hidden=true;
    parent.append(errorBox);
  }
  function makeHeader(title, subtitle, doneStyle, mono=false) {
    const titleNode=el('h2','',title);
    titleNode.id=headingId;
    return append(el('header','ip-header'+(mono?' ip-mono':'')),append(el('div'),titleNode,el('p','',subtitle)),button('Done',close,doneStyle));
  }
  function makePreview(mode, overrides={}) {
    const node=el('div','ip-preview ip-preview-'+mode);
    if (mode==='mechanismTile') node.setAttribute('aria-hidden','true');
    else { node.setAttribute('role','img'); node.setAttribute('aria-label',({paper:'Paper and type preview',type:'Typeface and ink preview',machine:'Selected slider and rail preview',desk:'Desk finish and accent preview',light:'Night lamp preview'})[mode]); }
    previews.push({node,mode,overrides});
    return node;
  }
  function cleanupPreviews() {
    for (const item of previews) item.renderer?.destroy();
    previews=[];
  }
  function hydratePreview(item) {
    const {node,mode,overrides}=item;
    const state={...prefs,...overrides};
    if (callbacks.renderPreview) {callbacks.renderPreview(node,state,mode);return;}
    if (mode==='type') {
      node.setAttribute('aria-label','Typeface and ink preview: '+labelFor('writingFont',state.writingFont)+', '+(usesWornInk(state)?'worn ribbon':'even ink'));
      drawTypePreview(node,state);return;
    }
    const paintMode=mode==='mechanismTile'?'machine':mode==='light'?'lamp':mode;
    if (!item.renderer) item.renderer=mountDeskPreview(node,state,paintMode);
    else item.renderer.update(state);
    styleWritingPreview(node,state);
    if(mode==='paper') {
      node.setAttribute('aria-label','Paper and type preview: '+['paperMotion','paper','paperTexture','paperEmbossing','writingFont'].map(key=>labelFor(key,state[key])).join(', ')+', margin style '+labelFor('marginStyle',state.marginStyle));
      const sampleText=state.paperMotion==='roll'?'The paper rises.\nThe next line waits.':'The rain is soft.\nA little room to write.';
      const host=item.renderer.surface??node;
      if (!item.sample) item.sample=el('span','ip-sample ip-paper-sample');
      const sample=item.sample;
      if (sample.parentNode!==host) host.append(sample);
      sample.textContent=sampleText;
      sample.classList.toggle('ip-sample-bordered',state.marginStyle!=='none');
      sample.classList.toggle('ip-sample-roll',state.paperMotion==='roll');
      sample.classList.toggle('ip-sample-bottom',state.paperStartPosition==='bottom');
    } else if(mode==='desk') {
      node.setAttribute('aria-label','Desk finish and accent preview: '+labelFor('deskFinish',state.deskFinish)+', '+labelFor('deskAccent',state.deskAccent));
    } else if(mode==='light') {
      node.setAttribute('aria-label','Night lamp preview: '+(state.nightMode?'warmth '+Math.round(state.lampWarmth*100)+' percent':'lamp off'));
    }
  }
  function select(key,label) {
    const wrapper=el('span','ip-select-wrap');
    const field=el('select','ip-select');
    field.setAttribute('aria-label',label);
    field.dataset.bind=key;
    const handwriting=key==='writingFont' ? el('optgroup') : null;
    if (handwriting) handwriting.label='Handwriting';
    for (const choice of choices[key]) {
      const option=el('option','',choice.label); option.value=choice.id;
      if (handwriting && isHandwriting(choice.id)) handwriting.append(option);
      else field.append(option);
    }
    if (handwriting) field.append(handwriting);
    field.addEventListener('change',()=>changeSettings({[key]:field.value}));
    const icon=el('span','ip-select-tip','⌃');icon.setAttribute('aria-hidden','true');
    return row(el('span','',label),append(wrapper,field,icon));
  }
  function toggle(key,label) {
    const field=el('input','ip-toggle');
    field.type='checkbox';field.setAttribute('role','switch');field.dataset.bind=key;
    field.addEventListener('change',()=>changeSettings({[key]:field.checked}));
    return append(el('label','ip-toggle-line'),el('span','',label),field);
  }
  let sliderId=0;
  function slider(key,label,{percentage=true,unit='pt',disabledBy=''}={}) {
    const field=el('input','ip-range'), out=el('output','ip-range-value');
    field.type='range'; [field.min,field.max]=bounds[key]; field.step=percentage?.01:1;
    field.setAttribute('aria-label',label); field.dataset.bind=key; field.id='ip-range-'+(++sliderId);
    out.htmlFor=field.id;out.dataset.valueFor=key;out.dataset.unit=percentage?'%':' '+unit;
    if (disabledBy) field.dataset.disableBy=disabledBy;
    field.addEventListener('input',()=>changeSettings({[key]:field.valueAsNumber}));
    return append(el('label','ip-range-line'),el('span','',label),field,out);
  }
  function options(key,label, style) {
    const field=el('div','ip-options ip-'+style);
    field.setAttribute('role','group');field.setAttribute('aria-label',label);
    for (const {id,label:caption,detail} of choices[key]) {
      const b=button('',()=>changeSettings({[key]:id}),'ip-option');
      b.dataset.choiceKey=key;b.dataset.choiceVal=id;b.setAttribute('aria-pressed','false');
      if (style==='segmented') b.textContent=caption;
      if (style==='swatches') {
        const dot=el('i'); dot.style.backgroundColor=detail; dot.setAttribute('aria-hidden','true');
        b.append(dot,el('span','',caption));
      }
      if (style==='sample-grid') {
        const preview=makeDeskSample(key,id);
        preview.classList.add('ip-choice-preview');
        b.setAttribute('aria-label',caption);
        if (detail) b.title=detail;
        b.append(preview,el('span','ip-option-title',caption));
      }
      if (style==='machine-grid') {
        b.setAttribute('aria-label',caption+' '+detail);
        b.append(makePreview('mechanismTile',{mechanismStyle:id}),el('span','ip-option-title',caption),el('small','',detail));
        b.title=caption+': '+detail;
      }
      if (style==='sound-grid') {
        b.setAttribute('aria-label',caption+' '+detail);
        b.dataset.disableBy='soundEnabled';
        b.append(el('span','ip-check'),append(el('span',''),el('span','ip-option-title',caption),el('small','',detail)));
      }
      field.append(b);
    }
    if (style==='sample-grid') {
      field.dataset.samples=key;
      const heading=el('div','ip-sample-heading',label);
      if (key==='paperTexture') heading.append(el('span','ip-note','Close-up'));
      if (key==='paperEmbossing') heading.append(el('span','ip-note','Full relief'));
      return append(el('div'),heading,field);
    }
    return style.endsWith('-grid')?field:row(el('span','',label),field);
  }
  const scenes=[
    ['Leather study','Leather · bronze lamps','leather','brassLamps'],
    ['Walnut study','Walnut · bronze lamps','walnut','brassLamps'],
    ['Warm oak','Honey oak · linen lamps','oak','linenLamps'],
    ...choices.deskFinish.filter(({id})=>id==='fireplace'||id==='rainyWindow')
      .map(({id,label,detail})=>[label,detail,id])
  ];
  function sceneChoices() {
    const out=el('div','ip-options ip-scenes');out.setAttribute('role','group');out.setAttribute('aria-label','Desk scenes');
    for (const [name,desc,deskFinish,deskAccent] of scenes) {
      const b=button('',()=>changeSettings(deskAccent ? {deskFinish,deskAccent} : {deskFinish}),'ip-option');
      b.dataset.scene=deskFinish;
      if (deskAccent) b.dataset.accent=deskAccent;
      b.setAttribute('aria-label',name+' '+desc);
      b.append(append(el('span','ip-scene-header'),el('span','ip-option-title',name),el('span','ip-check')),el('small','',desc));
      out.append(b);
    }
    return out;
  }
  function shape() { return [tab,prefs.paperTexture==='smooth',prefs.paperEmbossing==='none',isHandwriting(prefs.writingFont),prefs.wornInk,prefs.mechanismStyle==='classic',prefs.matchRailToStyle].join(); }
  function renderSettingsBody() {
    const top=body.scrollTop;
    const active=document.activeElement;
    const before=[active?.dataset.bind,active?.dataset.choiceKey, active?.dataset.choiceVal, active?.dataset.scene];
    cleanupPreviews();
    let nodes;
    switch (tab) {
      case 'paper':
        nodes=[makePreview('paper'),
          card('Page layout',null,options('paperMotion','Paper motion','segmented'),options('paperStartPosition','Start writing','segmented'),
            el('p','ip-note ip-start-note'),toggle('wideMargins','Wide margins')),
          card('Paper surface','Choose the feel of your sheet.',options('paper','Paper colour','swatches'),
            options('paperTexture','Texture','sample-grid'),prefs.paperTexture!=='smooth'&&slider('textureStrength','Texture detail'),toggle('curvedPaper','Curved upper corners'),
            options('marginStyle','Margin style','sample-grid')),
          card('Embossing','A quiet impression pressed into the paper.',options('paperEmbossing','Mark','sample-grid'),prefs.paperEmbossing!=='none'&&slider('embossingDepth','Relief'))];
        break;
      case 'type':
        nodes=[makePreview('type'),card('Typeface',null,select('writingFont','Writing font'),slider('fontSize','Type size',{percentage:false})),
          card('Ribbon & ink',null,!isHandwriting(prefs.writingFont)&&toggle('wornInk','Worn ribbon'),
            usesWornInk(prefs)&&slider('inkBuildup','Ink buildup'),
            usesWornInk(prefs)&&note('Uneven strikes leave some letters darker and thicker, others faint.'),
            slider('inkStrength','Ink darkness'),options('ribbon','Ribbon colour','swatches')),
          note('PDFs and interactive letters include your typeface. RTF readers need the font installed.')];
        break;
      case 'machine':
        nodes=[makePreview('machine'),
          card('Slider styles','The same little machine. A different character.',options('mechanismStyle','Slider styles','machine-grid')),
          card('Finishes',null,prefs.mechanismStyle==='classic'?options('capsule','Capsule colour','swatches'):toggle('matchRailToStyle','Match rail to style'),
            prefs.mechanismStyle==='classic'||!prefs.matchRailToStyle?select('rail','Rail finish'):row(el('span','','Rail finish'),el('span','ip-preferred-rail')))];
        break;
      case 'desk':
        nodes=[makePreview('desk'),card('Around the paper',null,sceneChoices(),options('deskFinish','Desk finish','sample-grid'),options('deskAccent','Desk objects','sample-grid'),
          row(toggle('widerFocusPaper','Wider paper in Focus Mode'),toggle('hideMachineInFocus','Hide typewriter in Focus Mode')),
          note('Desk scenes appear outside Focus Mode. Narrow windows tuck objects away. Your paper, embossing and roll settings stay as you chose them.'))];
        break;
      case 'sound': {
        const toggleAmbient=button('',()=>callbacks.onToggleAmbient?.(),'ip-emphasis ip-toggle-ambient');
        const ambient=card('Ambient sounds','Built-in sounds loop while you write. Press Ctrl+Shift+J to play or stop.',
          select('ambientSound','Sound'),slider('ambientVolume','Ambient volume'));
        ambient.classList.add('ip-ambient');
        ambient.firstChild.append(toggleAmbient);
        const preview=button('',()=>callbacks.onPreviewSound?.(),'ip-emphasis ip-preview-sound-button');
        preview.append(icon('play'),document.createTextNode('Preview sound'));
        nodes=[ambient,
          card('Typewriter sounds','The margin bell rings about seven character widths before the end of the line.',toggle('soundEnabled','Mechanical sounds'), options('typewriterSound','Typewriter sounds','sound-grid')),
          card('Listening level',null,slider('soundVolume','Typewriter volume',{disabledBy:'soundEnabled'}),
            row(preview,note('Keys, space bar, bell and return'))),
          note('Mute stops the mechanical sounds and preview immediately.')];
        break;
      }
      case 'light':
        nodes=[makePreview('light'),card('Night writing','A soft pool of light around the next sentence.',toggle('nightMode','Night writing'),
          slider('lampIntensity','Lamp intensity',{disabledBy:'nightMode'}),append(el('div'),slider('lampWarmth','Warmth',{disabledBy:'nightMode'}),append(el('div','ip-warmth'),el('span','','Cool white'),el('span','','Amber')))),
          note('You can also click the capsule on your writing desk to toggle its lamp.')];
        break;
      case 'storage': {
        const path=el('p','ip-path',storage.path||'Path unavailable');
        path.setAttribute('aria-label','Letters folder: '+path.textContent);
        const change=button(storage.available?'Change Location…':'Locate Library…',
          e=>run(storage.available?'changeStorage':'locateStorage',undefined,undefined,e.currentTarget),'ip-emphasis');
        nodes=[card('A home for your letters','Choose where Inkrail keeps your writing.',el('strong','ip-path-label','Letters folder'),path,
          append(el('div','ip-storage-actions'),change,button(callbacks.linuxHost?'Show in file manager':'Show in File Explorer',e=>run('revealStorage',undefined,undefined,e.currentTarget))),
          storage.available&&note('Choose a new or empty folder. Your letters, recently deleted letters and backups are copied there before future saves switch to the new location.'),
          storage.available&&note('Your previous folder stays intact as a safety copy. It will no longer receive changes.')),
          !storage.available&&card('Letters folder unavailable',null,note('Choose the existing folder containing Letters and Recently Deleted. Inkrail will save drafts from this session there as new letters. Export unsaved writing before closing the app.')),
          storage.message&&card('Storage update',null,note(storage.message)),
          note('Keep a separate backup of your letters folder. Inkrail does not sync changes between folders or devices.')];
        break;
      }
      case 'updates':
        updates ??= updatesCard(callbacks.onAction);
        nodes=[updates];
        break;
    }
    body.replaceChildren(...nodes.filter(Boolean));
    visibleShape=shape();body.scrollTop=top;
    if (before.some(Boolean)) {
      Array.from(body.querySelectorAll('[data-bind],[data-choice-key],[data-scene]'))
        .find(x=>x.dataset.bind===before[0]&&x.dataset.choiceKey===before[1]&&x.dataset.choiceVal===before[2]&&x.dataset.scene===before[3])
        ?.focus({preventScroll:true});
    }
    reflectSettings();
  }
  function reflectAmbient() {
    const toggle=body.querySelector('.ip-toggle-ambient');
    if (!toggle) return;
    const label=ambientActive?'Stop':'Play';
    toggle.setAttribute('aria-label',label+' ambient sound');
    toggle.replaceChildren(icon(ambientActive?'stop':'play'),document.createTextNode(label));
    toggle.disabled=!ambientActive&&prefs.ambientVolume===0;
  }
  function reflectSettings(renderPreviews=true) {
    body.style.setProperty('--sample-paper',choices.paper.find(x=>x.id===prefs.paper).detail);
    for (const f of body.querySelectorAll('[data-bind]')) {
      const value=prefs[f.dataset.bind];
      if (f.type==='checkbox') f.checked=value; else f.value=String(value);
    }
    for (const chosen of body.querySelectorAll('[data-choice-key]')) chosen.setAttribute('aria-pressed',String(prefs[chosen.dataset.choiceKey]===chosen.dataset.choiceVal));
    for (const pick of body.querySelectorAll('[data-scene]')) {
      const {scene,accent}=pick.dataset;
      pick.setAttribute('aria-pressed',String(prefs.deskFinish===scene&&(!accent||prefs.deskAccent===accent)));
    }
    for (const f of body.querySelectorAll('[data-disable-by]')) f.disabled=!prefs[f.dataset.disableBy];
    for (const out of body.querySelectorAll('[data-value-for]')) {
      const val=prefs[out.dataset.valueFor];out.value = (out.dataset.unit==='%'?Math.round(val*100):Math.round(val))+out.dataset.unit;
    }
    const preview=body.querySelector('.ip-preview-sound-button');
    if (preview) preview.disabled=!prefs.soundEnabled||prefs.soundVolume===0;
    reflectAmbient();
    const rail=body.querySelector('.ip-preferred-rail');
    if (rail) rail.textContent=labelFor('rail',preferredRail[prefs.mechanismStyle]);
    const start=body.querySelector('.ip-start-note');
    if (start) start.textContent=prefs.paperStartPosition==='top'?'Start near the top. The paper feeds upward when the writing reaches the lower band.':'Start at the lower writing line. Each new line feeds the paper upward.';
    if (renderPreviews) previews.forEach(hydratePreview);
  }
  function activateTab(id,{focus=false}={}) {
    if (!tabs.some(t=>t.toLowerCase()===id)) id='paper';
    if (id!==tab) stopAudio();
    tab=id;
    for (const btn of nav.querySelectorAll('[role="tab"]')) {
      const active=btn.dataset.tab===tab;
      btn.setAttribute('aria-selected',String(active));
      btn.tabIndex=active?0:-1;
      if (active) {
        body.setAttribute('aria-labelledby',btn.id);
        if (focus) btn.focus();
      }
    }
    footer.firstElementChild.textContent=tab==='updates'?'Updates are optional':
      tab==='storage'?'Your letters · Your chosen folder':(callbacks.linuxHost?'Saved on this device':'Saved on this PC')+' · Applies to your writing desk';
    clearError();
    body.scrollTop=0;
    renderSettingsBody();
  }
  function buildSettings() {
    const header=makeHeader('Make it yours.','A little character. A quieter desk.','ip-emphasis');
    nav=el('nav','ip-tabs');
    nav.setAttribute('role','tablist');nav.setAttribute('aria-label','Settings section');
    for (const [i,name] of tabs.entries()) {
      const id=name.toLowerCase();
      const b=button(name,()=>activateTab(id),'ip-tab');
      b.id='ip-tab-'+id;b.dataset.tab=id;b.setAttribute('role','tab');b.setAttribute('aria-controls','ip-settings-body');
      b.addEventListener('keydown',ev=>{
        let index;
        if (ev.key==='ArrowRight') index=(i+1)%tabs.length;
        else if (ev.key==='ArrowLeft') index=(i+tabs.length-1)%tabs.length;
        else if (ev.key==='Home') index=0;
        else if (ev.key==='End') index=tabs.length-1;
        else return;
        ev.preventDefault(); ev.stopPropagation();activateTab(tabs[index].toLowerCase(),{focus:true});
      });
      nav.append(b);
    }
    body=el('div','ip-settings-body');body.id='ip-settings-body';body.setAttribute('role','tabpanel');
    footer=append(el('footer','ip-settings-footer'),el('span'),el('span','','Made with ♥ by Aaryan Verma'));
    footer.lastElementChild.setAttribute('aria-label','Made with love by Aaryan Verma');
    dialog.replaceChildren(header,nav,body,footer);
    addError(dialog);
    dialog.insertBefore(errorBox,body);
    activateTab(tab);
  }
  function choiceSelect(choices) {
    const field=el('select','ip-select');
    for (const [id,name] of Object.entries(choices)) field.add(new Option(name,id));
    return field;
  }
  function buildPolaroids({page,index}) {
    const all=normalizePolaroids(page.polaroids);
    const missing=page.unavailablePhotoSheets?.length??0;
    const original=all.filter(photo=>photo.sheet===index), elsewhere=all.length-original.length+missing;
    const draft=original.map(photo=>({...photo,sheet:0}));
    const form=el('form','ip-polaroid-form');
    const heading=el('h2','','Polaroids');
    heading.id=headingId;
    const count=el('span','ip-note');
    count.setAttribute('aria-live','polite');
    const file=el('input');
    file.type='file';file.multiple=true;file.hidden=true;
    file.accept='image/png,image/jpeg,image/heic,image/heif,.png,.jpg,.jpeg,.heic,.heif';
    const chooseLabel=el('strong');
    const choose=append(button('',()=>file.click(),'ip-plain ip-photo-choose'),
      icon('photo'),chooseLabel,note('JPEG, PNG, HEIC or HEIF up to 10 MB each'));
    const pick=button('',()=>file.click(),'ip-plain ip-seal-pick');
    const remove=button('Remove',()=>{
      draft.splice(selected,1);
      clearError();
      renderDraft(Math.max(0,Math.min(selected,draft.length-1)));
      (draft.length?field:choose).focus();
    },'ip-plain ip-photo-remove');
    const gallery=el('div','ip-photo-gallery');
    const preview=el('div','ip-photo-preview');
    const field=el('input','ip-title-input');
    field.type='text';field.autocomplete='off';field.dir='auto';
    field.placeholder='A note on the print';
    const length=el('small');
    const caption=append(el('label','ip-seal-field'),append(el('span','ip-seal-label'),el('span','','Caption (optional)'),length),field);
    const controls=append(el('div','ip-photo-controls'),row(pick,remove),gallery,caption);
    const editor=append(el('div','ip-photo-editor'),preview,controls);
    const hint=note('');
    const apply=el('button','ip-emphasis');
    apply.type='submit';
    const actions=append(el('footer','ip-confirm-actions'),button('Cancel',close),apply);
    let selected=0, loading=false;
    function updateControls() {
      const total=elsewhere+draft.length;
      count.textContent='Page '+(index+1)+'  ·  '+total+' of '+maximumCount+' in letter';
      hint.textContent=missing?'Unavailable photos still count toward the limit. Reopen Inkrail after your photos sync.':
        total>=maximumCount?'This letter has all '+maximumCount+' photos. Remove one to add another.':
        'Inkrail saves a square crop below your writing on this page.';
      choose.disabled=pick.disabled=loading||total>=maximumCount;
      chooseLabel.textContent=loading?'Preparing photos…':'Choose photos…';
      pick.textContent=loading?'Preparing…':'＋ Add photos…';
      remove.disabled=loading;
      apply.textContent=original.length?'Save changes':draft.length>1?'Add Polaroids':'Add Polaroid';
      apply.disabled=loading || (original.length===draft.length && draft.every((photo,i)=>
        photo.jpeg===original[i].jpeg && photo.caption===original[i].caption));
    }
    function updateCaption(event) {
      if (event?.isComposing || !draft[selected]) return;
      const limited=prefix(field.value,maximumCaptionLength);
      if (limited!==field.value) field.value=limited;
      preview.querySelector('figcaption').textContent=draft[selected].caption=limited;
      length.textContent=Array.from(graphemes.segment(limited)).length+'/'+maximumCaptionLength;
      updateControls();
    }
    field.addEventListener('input',updateCaption);
    field.addEventListener('compositionend',updateCaption);
    function selectPhoto(i) {
      selected=i;
      Array.from(gallery.children).forEach((button,j)=>button.setAttribute('aria-pressed',String(i===j)));
      remove.setAttribute('aria-label','Remove photo '+(i+1));
      field.setAttribute('aria-label','Caption for photo '+(i+1));
      field.value=draft[i].caption;
      preview.replaceChildren(drawPolaroid(draft[i]));
      updateCaption();
    }
    function renderDraft(i) {
      editor.hidden=field.disabled=!draft.length;
      choose.hidden=!!draft.length;
      gallery.replaceChildren(...draft.map((photo,j)=>{
        const thumbnail=button('',()=>selectPhoto(j),'ip-photo-thumb');
        thumbnail.setAttribute('aria-label','Photo '+(j+1));
        const image=el('img');
        image.alt='';image.draggable=false;
        image.src='data:image/jpeg;base64,'+photo.jpeg;
        return append(thumbnail,image);
      }));
      if (draft.length) selectPhoto(i);
      else updateControls();
    }
    file.onchange=async()=>{
      const files=Array.from(file.files);
      if (!files.length||pick.disabled) return;
      file.value='';
      clearError();
      const remaining=maximumCount-elsewhere-draft.length;
      if (files.length>remaining) return report('Choose up to '+remaining+(remaining===1?' more photo.':' more photos.'));
      loading=true;
      updateControls();
      try {
        const added=[];
        // Decode one source at a time so a batch of large originals stays bounded.
        for (const source of files) {
          added.push(await readPolaroid(source));
          if (!form.isConnected) return;
        }
        const first=draft.length;
        draft.push(...added);
        renderDraft(first);
        field.focus();
      } catch (error) {
        if (form.isConnected) report(error);
      } finally {
        loading=false;
        updateControls();
      }
    };
    form.addEventListener('submit',async event=>{
      event.preventDefault();
      if (apply.disabled) return;
      if (await run('setPolaroids',page.id,{index,polaroids:draft},apply,true)) close();
    });
    form.append(row(heading,count),file,choose,editor,hint);
    addError(form);
    form.append(actions);
    dialog.replaceChildren(form);
    renderDraft(0);
  }
  function buildSeal(page, forExport) {
    const existing=normalizeSeal(page.seal);
    const draft={...(existing || defaultSeal)};
    const form=el('form','ip-seal-form');
    const heading=el('h2','',forExport?'Export interactive letter':'Letter seal');
    heading.id=headingId;
    const preview=el('div','ip-seal-preview');
    const textMode=button('Text',()=>selectMode(false),'ip-option');
    const imageMode=button('Image',()=>selectMode(true),'ip-option');
    const mode=append(el('div','ip-options ip-segmented'),textMode,imageMode);
    mode.setAttribute('role','group');mode.setAttribute('aria-label','Seal design');
    const field=el('input','ip-title-input');
    field.type='text';field.value=draft.text;field.autocomplete='off';
    const textLabel=el('label','ip-seal-field');
    textLabel.append(append(el('span','ip-seal-label'),el('span','','Seal text'),el('small','', 'Up to '+sealTextLimit+' characters')),field);
    const file=el('input');
    file.type='file';file.accept='image/png,image/jpeg';file.hidden=true;
    const pick=button('',()=>file.click(),'ip-plain ip-seal-pick');
    const imageField=append(el('div','ip-seal-field'),
      append(el('span','ip-seal-label'),el('span','','Seal image'),el('small','','PNG or JPEG, up to 10 MB')),
      file,pick,note('Transparent emblems work best.'));
    const apply=el('button','ip-emphasis',existing?'Save changes':'Apply seal');
    apply.type='submit';
    const options=forExport ? exportOptions(page,updateApply) : null;
    let seal;
    function selectMode(useImage) {
      textMode.setAttribute('aria-pressed',String(!useImage));
      imageMode.setAttribute('aria-pressed',String(useImage));
      textLabel.hidden=field.disabled=useImage;
      imageField.hidden=!useImage;
      clearError();
      previewDraft();
    }
    file.onchange=async()=>{
      const source=file.files[0];
      if (!source || pick.disabled) return;
      file.value='';
      clearError();
      pick.disabled=true;
      previewDraft();
      try { draft.emblemPNG=await readEmblem(source); }
      catch(error) { if (form.isConnected && !imageField.hidden) report(error); }
      finally {
        pick.disabled=false;
        if (form.isConnected) previewDraft();
      }
    };
    function updateApply() {
      apply.disabled=busy || !seal || (!imageField.hidden && pick.disabled) || (options && !options.valid());
    }
    function previewCard({png,direct},reminder) {
      const image=el('img','ip-qr-preview');
      image.alt=direct ? 'QR card containing the letter' : 'QR card that opens the Inkrail reader';
      const url=URL.createObjectURL(png);
      image.src=url;
      image.draggable=false;
      const instructions=(direct
        ? 'The code holds the entire letter link. You can send the PNG or print it.'
        : 'Send the original PNG as a file. The letter is too large for the code alone. Scan to open the reader, then choose the PNG there.')+reminder;
      const opened=openSub(direct?'Scan, then tap the seal':'Open with the original PNG',instructions,image,'Save PNG…',async trigger=>{
        if (!await run('saveQRCard',page.id,png,trigger)) return false;
        sub.close();
        close();
        callbacks.onNotice?.(instructions,'QR card saved');
        return true;
      });
      if (opened) sub.addEventListener('close',()=>URL.revokeObjectURL(url),{once:true});
      else URL.revokeObjectURL(url);
    }
    async function shareLetter(value,destination) {
      const qr=destination==='qrCard';
      const label=apply.textContent;
      form.inert=true;
      apply.textContent='Preparing…';
      const result=await run(qr?'makeQRCard':'makeReaderLink',page.id,value,apply);
      form.inert=false;
      apply.textContent=label;
      apply.focus();
      if (!result) return;
      const reminder=value.password===null ? '' : ' Share the password separately.';
      if (qr) return previewCard(result,reminder ? ' The seal is visible without the password.'+reminder : '');
      const fragment=result;
      const link=readerURL+'#'+fragment;
      async function deliver(saveFile,trigger) {
        const sent=saveFile ? await run('saveReaderFile',page.id,fragment,trigger)
                            : await run('copyReaderLink',page.id,link,trigger);
        if (!sent) return false;
        if (sub.open) sub.close();
        close();
        const message=saveFile ? 'Attach the .inkrail file and paste the reader address into your message. Your recipient can open the file there.'
                               : 'Paste the link into a message. It contains the letter, so there’s no need to attach a file.';
        callbacks.onNotice?.(message+reminder,saveFile?'File saved and reader address copied':'Reader link copied');
        return true;
      }
      if (link.length<=safeLength) {
        form.inert=true;
        if (!await deliver(false,apply)) { form.inert=false; apply.focus(); }
        return;
      }
      const canCopy=link.length<=maxLength;
      const title=canCopy ? 'This link may be cut short' : 'This letter is too large for a link';
      const warning='The link is '+link.length.toLocaleString()+' characters long. Email and messaging apps may cut off long links.';
      openSub(title,warning+' Save the whole letter as an .inkrail file. Inkrail will copy the reader address to send with it.',
        null,'Save .inkrail…',trigger=>deliver(true,trigger));
      if (canCopy) {
        const copy=button('Copy anyway',e=>deliver(false,e.currentTarget));
        sub.querySelector('.ip-confirm-actions').prepend(copy);
      }
    }
    function previewDraft() {
      const {shape,color}=draft;
      pick.textContent=pick.disabled?'Preparing image…':draft.emblemPNG?'Replace image…':'Choose image…';
      seal=imageField.hidden ? normalizeSeal({shape,color,text:field.value}) :
        draft.emblemPNG ? normalizeSeal(draft) : null;
      preview.replaceChildren(drawSeal(seal || {shape,color,text:''}));
      updateApply();
    }
    function updateText(event) {
      if (event.isComposing) return;
      const limited=limitSealText(field.value);
      if (field.value!==limited) field.value=limited;
      previewDraft();
    }
    field.addEventListener('input',updateText);
    field.addEventListener('compositionend',updateText);
    function choiceField(key,label,choices) {
      const field=choiceSelect(choices);
      field.value=draft[key];
      field.onchange=()=>{draft[key]=field.value;previewDraft();};
      return append(el('label','ip-seal-field'),el('span','',label),field);
    }
    const choices=append(el('div','ip-seal-choices'),choiceField('shape','Shape',sealShapes),choiceField('color','Wax color',sealColors));
    const actions=el('footer','ip-confirm-actions');
    if (existing && !forExport) actions.append(button('Remove seal',async e=>{
      if (await run('setSeal',page.id,null,e.currentTarget,true)) close();
    },'ip-plain ip-remove-seal'));
    actions.append(button('Cancel',close),apply);
    form.addEventListener('submit',async e=>{
      e.preventDefault();
      if (busy || apply.disabled) return;
      const value=options ? {seal,...options.value()} : seal;
      if (forExport && form.elements.destination.value!=='html') return shareLetter(value,form.elements.destination.value);
      form.inert=true;
      const saved=await run(forExport?'exportInteractive':'setSeal',page.id,value,apply,!forExport);
      form.inert=false;
      if (saved) close();
      else { updateApply(); apply.focus(); }
    });
    form.append(heading,preview,mode,textLabel,imageField,choices);
    if (options) form.append(options.section,exportDestination(apply));
    addError(form);
    form.append(actions);
    dialog.replaceChildren(form);
    selectMode(Boolean(draft.emblemPNG));
  }
  function exportDestination(apply) {
    const label=el('span','','Export as');
    label.id='ip-export-as';
    const picker=el('div','ip-options ip-segmented');
    picker.setAttribute('role','radiogroup');
    picker.setAttribute('aria-labelledby',label.id);
    picker.title='Inkrail creates your export on this computer. Nothing is uploaded.';
    const hint=note('');
    hint.setAttribute('aria-live','polite');
    for (const [id,title,action,description] of [
      ['html','HTML file','Save HTML file…','A single file that opens in a browser, even offline.'],
      ['readerLink','Reader link','Copy reader link','Paste the link into a message. It contains your letter.'],
      ['qrCard','QR card','Preview QR card…','Preview a scannable card, then save it as a PNG.']
    ]) {
      const input=el('input');
      input.type='radio';input.name='destination';input.value=id;
      input.defaultChecked=id==='html';
      input.onchange=()=>{
        apply.textContent=action;
        hint.textContent=description;
      };
      if (input.checked) input.onchange();
      picker.append(append(el('label','ip-option'),input,el('span','',title)));
    }
    return append(el('div','ip-export-as'),label,picker,hint);
  }
  function exportOptions(page,onChange) {
    const section=el('div','ip-export-options');
    const effect=choiceSelect(letterEffects);
    effect.name='effect';
    section.append(append(el('label','ip-seal-choices'),el('span','','After unfolding'),effect));
    function checkbox(name,label,checked=false) {
      const input=el('input');
      input.type='checkbox';
      input.name=name;
      input.defaultChecked=checked;
      section.append(append(el('label','ip-export-toggle'),input,el('span','',label)));
      return input;
    }
    const fan=canFanPhotos(page) ? checkbox('fanPhotos','Fan out photos on opening',true) : null;
    const toggle=checkbox('protectLetter','Require a password');
    const access=note('Anyone with a copy can read this letter.');
    section.append(access);
    const fields=el('div','ip-password-fields');
    const hint=note('Share the password separately. Inkrail can’t recover it.');
    const mismatch=note('The passwords don’t match.');
    mismatch.setAttribute('aria-live','polite');
    function field(name,label) {
      const input=el('input','ip-title-input');
      input.type='password'; input.name=name; input.autocomplete='new-password';
      input.spellcheck=false; input.autocapitalize='none';
      fields.append(append(el('label','ip-seal-field'),el('span','',label),input));
      return input;
    }
    const password=field('password','Password');
    const confirmation=field('confirmPassword','Confirm password');
    fields.append(hint,mismatch);
    fields.hidden=mismatch.hidden=true;
    section.append(fields);

    function validate() {
      const differs=confirmation.value.length>0 && password.value!==confirmation.value;
      mismatch.hidden=!differs;
      confirmation.setAttribute('aria-invalid',String(differs));
      onChange();
    }
    toggle.onchange=()=>{
      access.hidden=toggle.checked;
      fields.hidden=!toggle.checked;
      if (toggle.checked) password.focus();
      else { password.value=''; confirmation.value=''; }
      validate();
    };
    password.oninput=confirmation.oninput=validate;
    return {
      section,
      valid:()=>!toggle.checked || (password.value.length>0 && password.value===confirmation.value),
      value:()=>({effect:effect.value,fanPhotos:fan?.checked ?? false,password:toggle.checked ? password.value : null})
    };
  }
  function buildLibrary() {
    const header=makeHeader('Your letter box.','Everything you left on the page.','ip-plain',true);
    searchInput=el('input','ip-search');searchInput.type='search';
    searchInput.placeholder='Find a word, find a letter…';searchInput.setAttribute('aria-label', searchInput.placeholder);
    searchInput.spellcheck=false;searchInput.autocomplete='off';
    const clear=iconButton('clear','Clear search',()=>{searchInput.value='';searchInput.dispatchEvent(new Event('input'));searchInput.focus();});
    clear.hidden=true;
    searchInput.addEventListener('input',()=>{
      query=searchInput.value;
      clear.hidden=!query;
      renderLibraryRows();
    });
    const search=append(el('div','ip-search-line'),icon('search'),searchInput,clear);
    warningBox=el('p','ip-note ip-trash-warning');
    libraryList=el('div','ip-library-list');
    libraryList.setAttribute('role','region');
    libraryList.setAttribute('aria-label','Letters');
    bottom=el('footer','ip-library-footer');
    dialog.replaceChildren(header,search,warningBox,libraryList,bottom);
    addError(dialog);dialog.insertBefore(errorBox,libraryList);
    renderLibrary();
  }
  function renderLibrary() {
    dialog.querySelector('#'+headingId).textContent=showDeleted?'Recently deleted.':'Your letter box.';
    dialog.querySelector('.ip-header p').textContent=showDeleted?'Restorable for 30 days, then permanently deleted.':'Everything you left on the page.';
    warningBox.hidden=!showDeleted||!library.trashWarning;
    warningBox.textContent=showDeleted?(library.trashWarning||''):'';
    const toggleBtn=button(showDeleted?'Back to letters':'Recently deleted',async e=>{
      if (busy) return;
      const trigger=e.currentTarget;
      if (showDeleted) { showDeleted=false; clearError(); }
      else {
        showDeleted=true;
        const ok=await run('listTrash',undefined,undefined,trigger);
        if (!ok) showDeleted=false;
      }
      if (kind==='library') {
        searchInput.value='';
        searchInput.dispatchEvent(new Event('input'));
        libraryList.scrollTop=0;
        renderLibrary();
        bottom.firstElementChild?.focus({preventScroll:true});
      }
    });
    const right=el('div');
    if (!showDeleted) {
      right.append(button('Import',async e=>{ if (await run('import',undefined,undefined,e.currentTarget, true)) close(); }),
        button('+ New letter',async e=>{ if (await run('new',undefined,undefined,e.currentTarget, true)) close(); }));
    }
    bottom.replaceChildren(toggleBtn,right);
    renderLibraryRows();
  }
  function renderLibraryRows() {
    const active=document.activeElement;
    const before=[active?.dataset.page,active?.dataset.rowAction];
    const top=libraryList.scrollTop;
    const groups=letterGroups(showDeleted?library.deleted:library.pages,query);
    const children=[];
    libraryBusyButtons.clear();
    if (!groups.length) children.push(el('p','ip-empty',showDeleted&&!query?'No recently deleted letters.':'No letters found.'));
    for (const {month,pages} of groups) {
      const section=append(el('section','ip-month'),el('h3','',month));
      for (const page of pages) section.append(letterRow(page));
      children.push(section);
    }
    libraryList.replaceChildren(...children);
    libraryList.scrollTop=top;
    if (before[0]) {
      const replacement=Array.from(libraryList.querySelectorAll('button[data-page]')).find(b=>b.dataset.page===before[0]&&b.dataset.rowAction===before[1]);
      replacement?.focus({preventScroll:true});
    }
  }
  function letterRow(page) {
    const id=idOf(page), title=pageTitle(page), d=modified(page);
    const count=1+(page.text?.match(/\f/g)?.length??0);
    const selected=!showDeleted&&library.selectedID!=null&&String(library.selectedID).toLowerCase()===id.toLowerCase();
    const item=el('article','ip-letter-row'+(selected?' ip-current':''));
    item.dataset.page=id;
    let content;
    if (showDeleted) content=el('div','ip-open-letter');
    else {
      content=button('',async e=>{ if (await run('select',id,undefined,e.currentTarget,true)) close(); },'ip-open-letter');
      content.setAttribute('aria-label','Open '+title+(count>1?', '+count+' pages':''));
      if (selected) content.setAttribute('aria-current','true');
      markAction(content,id,'select');
    }
    const top=append(el('span','ip-letter-top'),el('span','ip-letter-title',title),el('time','',Number.isFinite(+d)?new Intl.DateTimeFormat(undefined,{day:'numeric'}).format(d):''));
    if (count>1) top.lastElementChild.before(el('span','ip-letter-pages',count+' pages'));
    if (Number.isFinite(+d)) top.lastElementChild.dateTime=d.toISOString();
    content.append(top,el('span','ip-letter-preview',pagePreview(page)||'An unwritten page.'));
    item.append(content);
    let controls=[];
    if (showDeleted) {
      const restore=button('Restore',e=>run('restore',id,undefined,e.currentTarget));
      restore.setAttribute('aria-label','Restore '+title);
      markAction(restore,id,'restore');controls.push(restore);
    } else {
      const versions=iconButton('history','Earlier versions of '+title,e=>openVersions(page,e.currentTarget));
      const rename=iconButton('edit','Rename '+title,()=>openRename(page));
      const del=iconButton('trash','Delete '+title,()=>openTrash(page));
      del.title='Move to Recently Deleted';
      markAction(rename,id,'rename');markAction(del,id,'trash');
      markAction(versions,id,'versions');
      controls.push(versions,rename,del);
      // Windows keyboard alternative to the visible rename icon.
      item.addEventListener('keydown',e=>{if(e.key==='F2'){e.preventDefault();openRename(page);}});
      item.addEventListener('contextmenu',e=>{e.preventDefault();openRename(page);});
    }
    item.append(append(el('span','ip-letter-actions'),...controls));
    return item;
  }
  function markAction(node,id,action) {
    node.dataset.page=id;node.dataset.rowAction=action;node.disabled=busy;
    libraryBusyButtons.add(node);
  }
  async function run(action,id,value,trigger,successFalsy=false) {
    if (busy) return false;
    const at=revision;
    const subAlert=sub.open?sub.querySelector('.ip-error'):null;
    if (subAlert) subAlert.hidden=true; else clearError();
    busy=true;
    const done=dialog.querySelector('.ip-header button');
    if(done) done.disabled=true;
    if(trigger) trigger.disabled=true;
    libraryBusyButtons.forEach(x=>{x.disabled=true;});
    let ok=false;
    try {
      const response=await callbacks.onAction?.(action,id,value);
      if (revision===at) ok=successFalsy ? response!==false : (response??true);
    } catch (error) {
      if (revision===at) {
        if (subAlert) {
          subAlert.textContent=error instanceof Error?error.message:String(error);
          subAlert.hidden=false;
        } else report(error);
      }
    } finally {
      if (revision===at) {
        busy=false;
        if(done) done.disabled=false;
        if(trigger) trigger.disabled=false;
        libraryBusyButtons.forEach(x=>{x.disabled=false;});
      }
    }
    return ok;
  }
  function openSub(title,detail,body,confirmLabel,confirm,returnFocus) {
    if (busy||sub.open) return false;
    returnFromSub=returnFocus;
    const titleNode=el('h3','',title);titleNode.id=subheadingId;
    const caption=note(detail); caption.id='ip-sub-caption';
    sub.setAttribute('aria-describedby',caption.id);
    const alert=el('p','ip-error');alert.setAttribute('role','alert');alert.hidden=true;
    const form=el('form','ip-confirm-form');
    const cancel=button(confirm?'Cancel':'Done',()=>{if(!busy) sub.close();});
    const submit=el('button',confirmLabel==='Move Letter'?'ip-emphasis ip-destructive':'ip-emphasis',confirmLabel);
    submit.type='submit';
    form.addEventListener('submit',async e=>{
      e.preventDefault();
      if (confirm && await confirm(submit) && sub.open) sub.close();
    });
    form.append(titleNode,...(body?[body]:[]),caption,alert,append(el('footer','ip-confirm-actions'),cancel,confirm&&submit));
    sub.replaceChildren(form);
    sub.showModal();
    (body||cancel).focus({preventScroll:true});
    return true;
  }
  async function openVersions(page,trigger) {
    const id=idOf(page), result=await run('versions',id,undefined,trigger);
    if (!result) return;
    const {pages,warnings=[]}=result;
    const focus={page:id,action:'versions'};
    if (!pages.length) {
      openSub('Earlier versions',[...warnings,'No earlier versions are available for this letter.'].join('\n'),null,null,null,focus);
      return;
    }
    const picker=el('select');
    picker.setAttribute('aria-label','Version');
    const date=new Intl.DateTimeFormat(undefined,{dateStyle:'medium',timeStyle:'medium'});
    pages.forEach((version,index)=>{
      const words=version.text.match(/\S+/gu)?.length??0;
      picker.append(el('option','',(index+1)+' · '+date.format(modified(version))+' · '+words+(words===1?' word':' words')));
    });
    const title=el('strong','ip-letter-title'),preview=el('div','ip-version-preview');
    preview.tabIndex=0;
    function display() {
      const version=pages[picker.selectedIndex];
      title.textContent=pageTitle(version);
      preview.replaceChildren();
      const photos=normalizePolaroids(version.polaroids);
      version.text.split('\f').forEach((text,i)=>{
        if(i)preview.append('\n\n─────\n\n');
        preview.append(text,polaroidRows(photos.filter(photo=>photo.sheet===i)));
      });
      preview.scrollTop=0;
    }
    picker.onchange=display;
    display();
    const content=append(el('div','ip-versions'),warnings.length?note(warnings.join('\n')):null,picker,title,preview);
    if (openSub('Earlier versions','Open a copy as a new letter. Your current version stays in the letter box.',content,'Open Copy',
      async submit=>{
        if (await run('openCopy',id,pages[picker.selectedIndex],submit,true)) {
          sub.close();
          close();
        }
      },focus)) picker.focus();
  }
  function openRename(page) {
    const field=el('input','ip-title-input');field.type='text';field.setAttribute('aria-label','Private title');
    field.placeholder='Private title';field.autocomplete='off';
    field.value=page.privateTitle||'';
    if (openSub('Rename letter','This title appears only in your letter box. Leave it blank to use the first line.',field,'Save',
      trigger=>run('rename',idOf(page),field.value,trigger),{page:idOf(page),action:'rename'})) field.select();
  }
  function openTrash(page) {
    openSub('Move this letter to Recently Deleted?','You can restore it from the letter box for 30 days. After that, it will be permanently deleted.',null,'Move Letter',
      trigger=>run('trash',idOf(page),undefined,trigger),{page:idOf(page),action:'trash'});
  }
  function update(values) {
    const next=normalizeSettings(values);
    const changed=Object.keys(defaults).filter(key=>prefs[key]!==next[key]);
    if (!changed.length) return;
    if (changed.some(k=>['soundEnabled','typewriterSound','soundVolume'].includes(k))) stopAudio();
    prefs=next;
    if (kind==='settings') {
      if (shape()!==visibleShape) renderSettingsBody();
      else reflectSettings();
    }
  }
  return {
    showSettings(section='paper') {
      const next=String(section).toLowerCase();
      if (kind==='settings' && dialog.open) {activateTab(next,{focus:true});return;}
      tab=tabs.some(t=>t.toLowerCase()===next)?next:'paper';
      open('settings');
    },
    showLibrary() { open('library'); },
    showSeal(page, forExport = false) { open('seal',page,forExport); },
    showPolaroids(page,index=0) { open('polaroids',{page,index}); },
    close,
    isOpen() {return dialog.open;},
    setAmbientActive(active) {
      ambientActive=active;
      if (kind==='settings'&&tab==='sound') reflectAmbient();
    },
    update,
    setLibrary(values={}) {
      library={...library,...values};
      if (kind==='library') {
        warningBox.hidden=!showDeleted||!library.trashWarning;
        warningBox.textContent=showDeleted?(library.trashWarning||''):'';
        renderLibraryRows();
      }
    },
    setStorage(values={}) {
      const before=storage;
      storage={...storage,...values};
      if (kind==='settings'&&tab==='storage'&&Object.keys(storage).some(key=>storage[key]!==before[key])) renderSettingsBody();
    },
    destroy() { if(sub.open) sub.close(); if(dialog.open) close(); dialog.remove(); sub.remove(); },
  };
}
