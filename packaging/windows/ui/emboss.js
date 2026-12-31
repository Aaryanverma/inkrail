import {defaults} from './defaults.js';

// The desk, lamp highlights and exported letter share one impression.
export function embossOpacity(depth) {
  const value = Number.isFinite(depth) ? depth : defaults.embossingDepth;
  return Math.pow(Math.max(0, Math.min(1, value)), .72);
}
export function embossPath(style) {
  if (style === 'monogram') return 'M30 14h40a16 16 0 0 1 16 16v40a16 16 0 0 1-16 16H30a16 16 0 0 1-16-16V30a16 16 0 0 1 16-16Z M29 32H44 M36.5 32V67 M29 67H44 M53 68V32H62 C78 32 78 51 62 51H53 M61 51L72 68';
  if (style === 'botanical') return 'M12 50a38 42 0 1 0 76 0a38 42 0 1 0-76 0Z M49 78C56 63 43 45 49 31 M51 65Q41 54 32 48 M49 57Q58 51 68 40 M48 69Q36 73 28 61Q40 59 48 69 M52 66Q62 56 70 57Q66 66 52 66 M47 51Q39 51 36 35Q45 39 47 51 M49 23Q56 22 54 29Q57 36 49 34Q41 36 44 29Q42 23 49 23 M30 42Q35 40 34 46Q34 51 30 50Q24 51 27 46Q25 42 30 42 M69 34Q75 33 73 38Q76 44 69 43Q63 44 65 39Q62 34 69 34';
  if (style === 'sunburst') {
    let rays = '';
    for(let i=0;i<32;i++){
      const a=i*Math.PI/16,r1=i%2===0?16:21,r2=i%2===0?37:31;
      rays += `M${48+Math.cos(a)*r1} ${48+Math.sin(a)*r1}L${48+Math.cos(a)*r2} ${48+Math.sin(a)*r2} `;
    }
    return 'M5 48a43 43 0 1 0 86 0a43 43 0 1 0-86 0Z M38 48a10 10 0 1 0 20 0a10 10 0 1 0-20 0Z ' + rays;
  }
  return '';
}
