// Inkrail's interchange uses JavaScript UTF-16 offsets, the same units as NSTextStorage.
import {normalizeSeal} from './seal.js';
import {hasLetterContent, maximumCount, normalizePolaroids, photoOnSheet} from './polaroid.js';

export const emphasis = Object.freeze({bold:1, italic:2, underline:4, strikethrough:8, code:16});
const tags = Object.freeze({strong:1, em:2, u:4, del:8});
const newline = /\r\n|[\n\r\u0085\u2028\u2029]/g;
// Only explicitly marked lines unescape unstyled text. Ordinary indented
// code and handwritten backslashes in other Markdown stay literal.
const inlineMarker = '<!--inkrail-inline-->';
const inlineDelimiters = /[*_~`<]/;
const trail = n => n >= 0xdc00 && n <= 0xdfff;

// Keep the saved letter as one searchable string. The editor and rich exports
// each work on a single sheet with its own UTF-16 offsets.
export function letterSheets(letter) {
  const text = letter.text ?? '';
  if (!text.includes('\f') && letter.polaroids === undefined) return [letter];
  const parts = text.split('\f'), runs = validateFormatting(text, letter.formatting);
  const photos = normalizePolaroids(letter.polaroids, parts.length);
  let start = 0, index = 0;
  return parts.map((part, position) => {
    const end = start + part.length, formatting = [];
    while (index < runs.length && runs[index].location < end) {
      const run = runs[index], lower = Math.max(start, run.location);
      const upper = Math.min(end, run.location + run.length);
      if (lower < upper) formatting.push({location:lower-start, length:upper-lower, emphasis:run.emphasis});
      if (run.location + run.length > end) break;
      index++;
    }
    start = end + 1;
    const sheet = {...letter, text:part, formatting};
    const local = photos.filter(p => p.sheet === position).map(p => photoOnSheet(p, 0));
    if (local.length) sheet.polaroids = local;
    else delete sheet.polaroids;
    if (position !== parts.length - 1) delete sheet.seal;
    return sheet;
  });
}

export function joinSheets(letter, sheets) {
  const formatting = [], photos = [];
  let offset = 0, position = 0;
  for (const sheet of sheets) {
    for (const run of sheet.formatting ?? []) formatting.push({...run, location:offset+run.location});
    offset += sheet.text.length + 1;
    // A paste can insert several form feeds into the current editor.
    // Its photos stay after the suffix on the final resulting sheet.
    if (sheet.text.includes('\f')) position += sheet.text.split('\f').length - 1;
    for (const photo of normalizePolaroids(sheet.polaroids, 1)) photos.push(photoOnSheet(photo, position));
    position++;
  }
  const result = {...letter, text:sheets.map(sheet => sheet.text).join('\f'), formatting};
  if (photos.length) result.polaroids = photos.slice(0, maximumCount);
  else delete result.polaroids;
  if (!hasLetterContent(result)) delete result.seal;
  return result;
}

export function validateFormatting(text, runs) {
  const result = [];
  let end = 0;
  for (const run of (Array.isArray(runs) ? runs.filter(x => x && typeof x === 'object').slice() : []).sort((a,b) => a.location-b.location)) {
    const {location:l,length:n} = run, m = Number.isSafeInteger(run.emphasis) ? run.emphasis & 31 : 0;
    if (!m || !Number.isSafeInteger(l) || !Number.isSafeInteger(n) || l < end || n < 1 || l+n > text.length ||
        trail(text.charCodeAt(l)) || trail(text.charCodeAt(l+n))) continue;
    result.push({location:l,length:n,emphasis:m}); end=l+n;
  }
  return result;
}
export function expandFormatting(text,runs) {
  const styles = new Uint8Array(text.length);
  for(const {location,length,emphasis:m} of validateFormatting(text,runs)) styles.fill(m,location,location+length);
  return styles;
}
export function compactFormatting(styles) {
  const result=[];
  for(let i=0;i<styles.length;) {
    const m=styles[i], start=i++;
    while(i<styles.length&&styles[i]===m) i++;
    if(m) result.push({location:start,length:i-start,emphasis:m});
  }
  return result;
}
export function blockPrefix(text) {
  const m=/^(#{1,6}|>|[-*+]|[0-9]{1,9}[.)])[ \t]/.exec(text);
  if (!m) return null;
  return {kind:m[1][0]==='#'?'heading':m[1]==='>'?'quote':'list', level:m[1].length, source:m[0]};
}
function openFenceAtEnd(text) {
  return text.includes('```') || text.includes('~~~') ? scanMarkdownLines(text).fence : '';
}

export function markdownLines(text) {
  return scanMarkdownLines(text).lines;
}

// Rich exports show the same heading text as the editor. Keep offsets in
// the original string when omitting markers or crossing paragraph breaks.
export function* formattedParagraphs({text='', formatting}) {
  const styles = expandFormatting(text, formatting);
  for (let {start, end, block, literal} of markdownLines(text)) {
    const prefix = block && text.slice(start + block.source.length, end).trim() ? block : null;
    if (prefix?.kind === 'heading') start += prefix.source.length;
    const spans = [];
    for (let i = start; i < end;) {
      const from = i, mask = styles[i++];
      while (i < end && styles[i] === mask) i++;
      spans.push({text: text.slice(from, i), mask});
    }
    yield {prefix, literal, spans};
  }
}

function scanMarkdownLines(text) {
  let fence='', start=0, match, lines=[];
  const breaks = new RegExp(newline.source,'g');
  const line=(end,next) => {
    const body=text.slice(start,end), boundary=/^ {0,3}(`{3,}|~{3,})(.*)$/u.exec(body);
    let marker='';
    if(boundary) {
      const [,head,tail]=boundary;
      if(fence ? head.startsWith(fence)&&/^[ \t]*$/.test(tail) : head[0]!=='`'||!tail.includes('`')) marker=head;
    }
    const indented=!fence&&!marker&&/^( {4}|\t)/.test(body);
    const literal=Boolean(fence||marker)||indented;
    const block=literal?null:blockPrefix(body);
    let inline=literal?end:start;
    if(!literal) for(let prefix;(prefix=blockPrefix(text.slice(inline,end)));) inline+=prefix.source.length;
    lines.push({start,end,next,inline,literal,block,indented});
    if(marker) fence=fence?'':marker;
    start=next;
  };
  while((match=breaks.exec(text))) line(match.index,breaks.lastIndex);
  line(text.length,text.length);
  return {lines,fence};
}
function edge(s,i) {
  if(i<0||i>=s.length) return 0;
  if(trail(s.charCodeAt(i))) i--;
  const c=String.fromCodePoint(s.codePointAt(i));
  return /\s/u.test(c)?0:/[\p{P}\p{S}]/u.test(c)?1:2;
}
function isEscaped(s,i,start) {
  let j=i;
  while(j>start&&s[j-1]==='\\') j--;
  return (i-j)%2!==0;
}
function afterBalanced(s,i,end,a,b) {
  let depth=1;
  for(i++; i<end&&depth;i++) {
    if(s[i]==='\\' && i+1<end) i++;
    else if(s[i]===a) depth++;
    else if(s[i]===b) depth--;
  }
  return i;
}
// Index possible closers by width once, even on lines with many stray runs.
function lastBacktickRuns(s,start,end) {
  const last=new Map();
  for(const match of s.slice(start,end).matchAll(/`+/g)) last.set(match[0].length,start+match.index);
  return last;
}
function scan(s,start,end,importing) {
  const pending=new Map(), spans=[];
  let code, unclosed, lastBackticks, checkedLabelEnd=start;
  function open(k,a,b) { if(!pending.has(k)) pending.set(k,[]); pending.get(k).push([a,b]); }
  function pair(left,a,b,m) {
    if(left && left[1]<a) spans.push({start:left[0],bodyStart:left[1],bodyEnd:a,end:b,emphasis:m});
  }
  for(let i=start;i<end;) {
    const a=i, c=s[i++];
    if(!('*_~`['.includes(c)||(importing&&c==='<'))) continue;
    const escaped=isEscaped(s,a,start);
    if (!code && escaped) continue;
    if(!code&&!escaped&&c==='['&&a>=checkedLabelEnd) {
      // Bare brackets can enclose formatting. Protect links and unfinished
      // labels while typing, and scan each bracket group at most once.
      const after=afterBalanced(s,a,end,'[',']');
      checkedLabelEnd=after;
      const next=after<end?s[after]:'';
      if(next==='('||next==='[') i=afterBalanced(s,after,end,next,next==='('?')':']');
      else if(!importing||(a===start&&next===':'&&after+1<end)) i=after;
      continue;
    }
    if(!code&&!escaped&&c==='<'&&importing&&/[a-z/]/i.test(s[i]||'')) {
      const tail=s.indexOf('>',i);
      if(tail<0||tail>=end) return {spans,unclosed:unclosed??a};
      const closing=s[i]==='/';
      const tag=s.slice(i+Number(closing),tail).toLowerCase();
      i=tail+1;
      if(Object.hasOwn(tags,tag)) {
        if(closing) pair(pending.get(tag)?.pop(),a,i,tags[tag]);
        else open(tag,a,i);
      }
      continue;
    }
    if(!'*_~`'.includes(c)) continue;
    while(i<end&&s[i]===c) i++;
    const length=i-a;
    if(c==='`') {
      if(code && code[1]-code[0]===length) { pair(code,a,i,16); code=undefined; }
      else if(!code) {
        // Only paired backticks shield markup on import. While typing the
        // writer may still finish an open code span.
        if(importing) lastBackticks??=lastBacktickRuns(s,start,end);
        if(importing && (lastBackticks.get(length)??-1)<=a) unclosed??=a;
        else code=[a,i];
      }
      continue;
    }
    if(code||escaped||(c==='~'?length!==2:length>3)) continue;
    // Don't turn 2*3*4 into 234 when the second '*' is typed.
    if(c==='*'&&length===1&&!pending.get('*')?.length&&a>start&&i<end&&/\d/.test(s[a-1])&&/\d/.test(s[i])) continue;
    const m=c==='~'?8:length===1?2:length===2?1:3, key=s.slice(a,i);
    const before=edge(s,a-1),after=edge(s,i),left=after!==0&&(after!==1||before!==2),right=before!==0&&(before!==1||after!==2);
    const canOpen=left&&(c!=='_'||!right||before===1),canClose=right&&(c!=='_'||!left||after===1);
    if(canClose&&pending.get(key)?.length) pair(pending.get(key).pop(),a,i,m);
    else if(canOpen) open(key,a,i);
  }
  return {spans,unclosed};
}
export function shortcutAt(text,caret) {
  const c=text[caret-1];
  if(!c||!'*_~`'.includes(c)||text[caret]===c) return null;
  const line=markdownLines(text).find(x=>x.start<=caret-1&&x.end>=caret);
  if(!line||line.literal) return null;
  return scan(text,line.start,caret,false).spans.findLast(x=>x.end===caret)||null;
}
function unescapeStyled(source) {
  return source.replace(/\\([\p{P}\p{S}])/gu,'$1').replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&amp;','&');
}
function splitSealFooter(markdown) {
  const footer = /(?:\r\n\r\n|\n\n|^)(<p data-inkrail-seal="([a-z]+) ([a-z]+)"( data-inkrail-closed-fence)?(?: data-inkrail-emblem="([A-Za-z0-9+/=]+)")?>✦ ([^<>\r\n]+) ✦<\/p>)(?:\r?\n)?$/u.exec(markdown);
  if (!footer) return [markdown];
  const [, markup, shape, color, closesFence, emblemPNG, inscription] = footer;
  const text = inscription.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');
  const seal = normalizeSeal({text, shape, color, emblemPNG});
  if (!seal || markdownFooter(seal, closesFence) !== markup) return [markdown];
  const body = bodyBeforeMarker(markdown.slice(0, footer.index), closesFence);
  return body === null ? [markdown] : [body, seal];
}

function bodyBeforeMarker(body, closesFence) {
  if (!closesFence) return openFenceAtEnd(body) ? null : body;
  const closing = /(?:\r\n\r\n|\n\n)(`{3,}|~{3,})$/u.exec(body);
  if (!closing) return null;
  const original = body.slice(0, closing.index);
  return openFenceAtEnd(original) === closing[1] ? original : null;
}

// Recognize only complete Inkrail prints at the end of a sheet. Other
// Markdown images and examples inside fenced blocks remain editable text.
function importSheet(markdown, limit) {
  const photos = [];
  while (photos.length < limit) {
    const match = /(?:\r\n\r\n|\n\n|^)(<img data-inkrail-polaroid( data-inkrail-closed-fence)? src="data:image\/jpeg;base64,([A-Za-z0-9+/=]+)" alt="([^"<>\r\n]*)">)(?:\r?\n)?$/u.exec(markdown);
    if (!match) break;
    const [, markup, closesFence, jpeg, alt] = match;
    const caption = alt.replaceAll('&quot;', '"').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');
    const [photo] = normalizePolaroids([{sheet:0, jpeg, caption}]);
    if (!photo || markdownPhoto(photo, closesFence) !== markup) break;
    const body = bodyBeforeMarker(markdown.slice(0, match.index), closesFence);
    if (body === null) break;
    photos.unshift(photo);
    markdown = body;
  }
  const sheet = importMarkdownBody(markdown);
  if (photos.length) sheet.polaroids = photos;
  return sheet;
}

export function importMarkdown(source) {
  const marker = /(?:\r\n\r\n|\n\n)<hr data-inkrail-page-break( data-inkrail-closed-fence)?>(?:\r\n\r\n|\n\n)/gu;
  const sheets = [];
  let start = 0, remaining = maximumCount;
  for (const match of source.matchAll(marker)) {
    const body = bodyBeforeMarker(source.slice(start, match.index), match[1]);
    if (body === null) continue; // A literal example inside a code fence.
    const sheet = importSheet(body, remaining);
    sheets.push(sheet);
    remaining -= sheet.polaroids?.length ?? 0;
    start = match.index + match[0].length;
  }
  const [last, seal] = splitSealFooter(source.slice(start));
  sheets.push(importSheet(last, remaining));
  const letter = sheets.length === 1 ? sheets[0] : joinSheets({}, sheets);
  if (seal && hasLetterContent(letter)) letter.seal = seal;
  return letter;
}

function importMarkdownBody(markdown) {
  let text='';
  const formatting=[];
  function append(content,m=0,escaped=false) {
    if(!content) return;
    if((escaped || m) && !(m&16)) content=unescapeStyled(content);
    const previous=formatting.at(-1);
    if(m && previous?.emphasis===m && previous.location+previous.length===text.length) previous.length+=content.length;
    else if(m) formatting.push({location:text.length,length:content.length,emphasis:m});
    text+=content;
  }
  for(const line of markdownLines(markdown)) {
    if (markdown.startsWith('<p data-inkrail-seal=', line.start) || markdown.startsWith('<img data-inkrail-polaroid', line.start)) {
      append(markdown.slice(line.start, line.next));
      continue;
    }
    const escaped=line.inline<line.end && markdown.startsWith(inlineMarker,line.inline);
    const offset=escaped?inlineMarker.length:0;
    const boundaries=[];
    for(const span of scan(markdown,line.inline+offset,line.end,true).spans) {
      let {start,bodyStart,bodyEnd,end,emphasis:m}=span;
      if(m===16&&markdown[bodyStart]===' '&&markdown[bodyEnd-1]===' '&&/[^ ]/.test(markdown.slice(bodyStart,bodyEnd))) { bodyStart++; bodyEnd--; }
      boundaries.push([start,bodyStart,m,1],[bodyEnd,end,m,-1]);
    }
    boundaries.sort((a,b)=>a[0]-b[0]);
    append(markdown.slice(line.start,line.inline));
    let cursor=line.inline+offset,style=0;
    const depth=new Uint32Array(5);
    for(const [start,end,m,delta] of boundaries) {
      if(start<cursor) continue;
      append(markdown.slice(cursor,start),style,escaped);
      for(let i=0;i<5;i++) if(m&(1<<i)) {
        depth[i]+=delta;
        if(depth[i]) style|=1<<i; else style&=~(1<<i);
      }
      cursor=end;
    }
    append(markdown.slice(cursor,line.next),0,escaped);
  }
  return {text,formatting};
}
function markdownSpan(text,start,end,m) {
  const raw=text.slice(start,end), trimmed=raw.trim();
  if(!trimmed) return raw;
  const boundary=c=>c===undefined||/[\s.,;:!?()]/u.test(c);
  const marker=boundary(text[start-1])&&boundary(text[end])?({1:'**',2:'*',8:'~~'})[m]:null;
  const names=Object.keys(tags).filter(tag=>m&tags[tag]);
  let content=trimmed;
  if(m&16) {
    const max=Math.max(0,...(content.match(/`+/g)||[]).map(x=>x.length));
    const fence='`'.repeat(max+1), pad=/^`|`$/.test(content)?' ':'';
    content=fence+pad+content+pad+fence;
  } else {
    content=content.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replace(/[\\`*_\[\]~|]/g,'\\$&');
  }
  return raw.slice(0,raw.indexOf(trimmed))+(marker??names.map(x=>'<'+x+'>').join(''))+content+
    (marker??names.reverse().map(x=>'</'+x+'>').join(''))+raw.slice(raw.indexOf(trimmed)+trimmed.length);
}
function markdownFooter(seal, closesFence) {
  const inscription = seal.text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  const attribute = closesFence ? ' data-inkrail-closed-fence' : '';
  const emblem = seal.emblemPNG ? ` data-inkrail-emblem="${seal.emblemPNG}"` : '';
  return `<p data-inkrail-seal="${seal.shape} ${seal.color}"${attribute}${emblem}>✦ ${inscription} ✦</p>`;
}

function markdownPhoto(photo, closesFence) {
  const alt = photo.caption.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  const attribute = closesFence ? ' data-inkrail-closed-fence' : '';
  return '<img data-inkrail-polaroid' + attribute + ' src="data:image/jpeg;base64,' + photo.jpeg + '" alt="' + alt + '">';
}

export function exportPlainText(page) {
  const seal = normalizeSeal(page.seal);
  const text = (page.text ?? '').replaceAll('\f', '\n\f\n');
  return seal && hasLetterContent(page) ? text + (text ? '\n\n' : '') + '✦ ' + seal.text + ' ✦' : text;
}

export function importPlainText(text) {
  return {text:text.replace(/\r\n\f\r\n|\n\f\n|\r\f\r/g, '\f')};
}

export function exportMarkdown(page) {
  const sheets = letterSheets(page), seal = hasLetterContent(page) && normalizeSeal(page.seal);
  return sheets.map((sheet, index) => {
    let body = markdownBody(sheet);
    const last = index === sheets.length - 1;
    if (last && !seal && !sheet.polaroids) return body;
    let fence = openFenceAtEnd(body);
    if (fence) body += '\n\n' + fence;
    for (const photo of sheet.polaroids ?? []) {
      body += (body ? '\n\n' : '') + markdownPhoto(photo, fence);
      fence = '';
    }
    if (last) return seal ? body + (body ? '\n\n' : '') + markdownFooter(seal, fence) : body;
    return body + '\n\n<hr data-inkrail-page-break' + (fence ? ' data-inkrail-closed-fence' : '') + '>\n\n';
  }).join('');
}

function needsInlineEscaping(text,start,end,runs,index) {
  if(start>=end) return false;
  if(text.startsWith(inlineMarker,start)) return true;
  const raw=text.slice(start,end), styled=index<runs.length && runs[index].location<end;
  // A literal backslash just before a style would escape its opening tag.
  if(styled && raw.includes('\\')) {
    let plainStart=start;
    for(let i=index;i<runs.length && runs[i].location<end;i++) {
      const run=runs[i];
      if(isEscaped(text,run.location,plainStart)) return true;
      plainStart=run.location+run.length;
    }
  }
  if(!inlineDelimiters.test(raw)) return false;
  const {spans,unclosed}=scan(text,start,end,true);
  // A stray backtick could pair with a generated code delimiter, and an
  // unfinished tag could swallow a generated opening marker.
  if(unclosed!==undefined) {
    for(let i=index;i<runs.length && runs[i].location<end;i++) {
      if(runs[i].location>unclosed) return true;
    }
  }
  return spans.some(span=>{
    // Spans arrive in closing order. A single run covering both delimiters
    // already protects the entire span in markdownSpan.
    while(index<runs.length && runs[index].location+runs[index].length<span.end) index++;
    return index===runs.length || runs[index].location>span.start;
  });
}

function markdownBody({text='',formatting}) {
  const runs=validateFormatting(text,formatting);
  if(!runs.length && !inlineDelimiters.test(text)) return text;
  let out='',i=0;
  for(const l of markdownLines(text)) {
    const styledIndent=l.indented && i<runs.length && runs[i].location<l.end;
    const inline=styledIndent?l.start:l.inline;
    const escaped=styledIndent || needsInlineEscaping(text,inline,l.end,runs,i);
    out+=text.slice(l.start,inline);
    if(escaped) out+=inlineMarker;
    let cursor=inline;
    const plain=limit=>escaped?markdownSpan(text,cursor,limit,0):text.slice(cursor,limit);
    while(i<runs.length) {
      const r=runs[i],end=r.location+r.length;
      if(r.location>=l.next) break;
      const a=Math.max(r.location,inline), b=Math.min(end,l.end);
      if(a<b) { out+=plain(a)+markdownSpan(text,a,b,r.emphasis); cursor=b; }
      if(end>l.next) break;
      i++;
    }
    out+=plain(l.next);
  }
  return out;
}
