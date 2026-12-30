import { watchHearth } from './hearth.js';

// Opening and stretchable wall boundaries in the 1536 × 1024 study artwork.
const artwork = {
  fireplace:   {start:650, end:1250, x:105, y:476, width:331, height:322},
  rainyWindow: {start:280, end:870, x:989, y:80, width:395, height:601}
};

// Crop around the opening on the same wall as the full scene. The still
// fire and glass are provided by CSS without starting any motion observers.
export function makeSceneSample(finish) {
  const art = artwork[finish], scale = 140 / 1024;
  const wall = document.createElement('span'), opening = document.createElement('span');
  wall.className = 'ink-desk__scene';
  opening.className = 'ink-desk__opening';
  wall.style.cssText = `width:${1536*scale}px;height:${1024*scale}px;background-size:cover;
    top:calc(50% - ${(art.y+art.height/2)*scale}px);${finish==='fireplace'?'right':'left'}:auto`;
  opening.style.cssText = `left:${art.x*scale}px;top:${art.y*scale}px;width:${art.width*scale}px;height:${art.height*scale}px`;
  wall.append(opening);
  return wall;
}

// Only the media inside the aperture moves. The scene and its animation clock
// are independent of the editor and its full-window texture canvas.
export function mountDeskScene(table, finish, sample) {
  const fire = finish === 'fireplace';
  const art = artwork[finish];
  const scene = document.createElement('div');
  const left = document.createElement('div');
  const right = document.createElement('div');
  const opening = document.createElement('div');
  const media = document.createElement('canvas');
  const shadow = fire ? document.createElement('div') : null;
  scene.className = 'ink-desk__scene';
  left.className = right.className = 'ink-desk__wall';
  opening.className = 'ink-desk__opening';
  opening.append(media);
  scene.append(left, right);
  if (shadow) {
    shadow.className = 'ink-desk__hearth-shade';
    scene.append(shadow);
  }
  scene.append(opening);
  table.append(scene);

  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const ctx = fire ? null : media.getContext('2d');
  // Match moving drop sizes to the photograph, including the scaled settings preview.
  const glassHeight = 600;
  let glassWidth = 0;
  let visible = false, destroyed = false, frame = null, lastTime = 0;
  let stopHearth;
  function rain(now) {
    if (now - lastTime >= 32) {
      ctx.clearRect(0, 0, glassWidth, glassHeight);
      drawPane(ctx, glassWidth, glassHeight, now/1000, sample, 721);
      lastTime = now;
    }
    frame = requestAnimationFrame(rain);
  }
  function sync() {
    if (destroyed) return;
    // A window beside another app can stay visible after losing focus.
    const active = visible && !document.hidden && document.hasFocus() && !reduced.matches;
    if (fire) {
      if (active && !stopHearth) stopHearth = watchHearth(media, shadow);
      else if (!active && stopHearth) {
        stopHearth();
        stopHearth = null;
      }
    } else if (!active) {
      cancelAnimationFrame(frame);
      frame = null;
      ctx.clearRect(0, 0, glassWidth, glassHeight);
    } else if (frame === null) frame = requestAnimationFrame(rain);
  }
  const observer = new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    sync();
  });
  observer.observe(opening);
  reduced.addEventListener('change', sync);
  document.addEventListener('visibilitychange', sync);
  window.addEventListener('blur', sync);
  window.addEventListener('focus', sync);
  return {
    finish,
    resize(g) {
      // Lift the study behind the desk. The opening stays on the same side
      // when swapping objects, and the header shade stays fixed on screen.
      const wallY = g.tabletopHeight ? -g.height*(fire ? .095 : .025) : 0;
      const scale = g.height/1024;
      const width = art.width*scale, height = art.height*scale;
      // Keep the fire or glass in view as the margins narrow. Only the side
      // containing the opening is cropped, preserving the opposite bookshelf.
      const jamb = (fire ? art.x : 1536-art.x-art.width)*scale;
      const cut = Math.max(0, jamb - .20*g.gutter,
        (fire ? 260 : 255)*scale - .94*g.gutter, jamb + width - (g.width-g.gutter));
      const leftOrigin = fire ? -cut : 0;
      const rightOrigin = g.width - 1536*scale + (fire ? 0 : cut);
      // Match DeskSceneLayout.study. In portrait trim the inner edges of the
      // side slices behind the paper, keeping both at the full height scale.
      const leftWidth = leftOrigin + art.start*scale;
      const rightWidth = g.width - (rightOrigin + art.end*scale);
      const available = g.width - Math.min(g.width*.08, g.paperWidth*.25);
      const start = Math.min(leftWidth, Math.max(available/2, available-rightWidth));
      const end = g.width - Math.min(rightWidth, Math.max(available/2, available-leftWidth));
      const sourceStart = (start-leftOrigin)/scale, sourceEnd = (end-rightOrigin)/scale;
      const middle = (end-start)/(sourceEnd-sourceStart);
      // Extend the blank wall under both side slices to avoid rounding seams.
      scene.style.backgroundSize = 1536*middle+'px 100%';
      scene.style.backgroundPosition = start-sourceStart*middle+'px '+wallY+'px';
      left.style.width = start+'px';
      right.style.left = end+'px';
      left.style.backgroundSize = right.style.backgroundSize = 1536*scale+'px 100%';
      left.style.backgroundPosition = leftOrigin+'px '+wallY+'px';
      right.style.backgroundPosition = rightOrigin-end+'px '+wallY+'px';

      const openingX = (fire ? leftOrigin : rightOrigin)+art.x*scale;
      if (g.tabletopHeight) table.style.setProperty('--reflection-x',openingX+width/2+'px');
      Object.assign(opening.style, {
        left: openingX+'px', top: wallY+art.y*scale+'px',
        width: width+'px', height: height+'px'
      });
      if (fire) {
        Object.assign(shadow.style, {
          left: openingX+width/2+'px', top: wallY+(art.y+art.height/2)*scale+'px',
          width: width*3.2+'px', height: width*3.2+'px'
        });
      } else {
        const dpr = Math.min(2, window.devicePixelRatio || 1);
        glassWidth = glassHeight*width/height;
        media.width = Math.ceil(width*dpr);
        media.height = Math.ceil(height*dpr);
        ctx.setTransform(media.width/glassWidth, 0, 0, media.height/glassHeight, 0, 0);
      }
    },
    destroy() {
      destroyed = true;
      observer.disconnect();
      reduced.removeEventListener('change', sync);
      document.removeEventListener('visibilitychange', sync);
      window.removeEventListener('blur', sync);
      window.removeEventListener('focus', sync);
      stopHearth?.();
      cancelAnimationFrame(frame);
      scene.remove();
    }
  };
}

function drawPane(ctx, width, height, t, sample, seed) {
  // Three depths of wind-driven rain behind the glass.
  const wind = .075 + .024 * Math.sin(t * .7);
  const count = Math.min(500, Math.floor((width+30)*height / 7600));
  ctx.lineCap = 'round';
  for (let depth = 0; depth < 3; depth++) {
    ctx.strokeStyle = 'rgb(187 221 240 / ' + (.09 + depth * .06) + ')';
    ctx.lineWidth = .7 + depth * .35;
    ctx.beginPath();
    for (let i = 0; i < count; i++) {
      const id = seed + i*3 + depth;
      const speed = 510 + depth*225 + 210*sample(id, 3);
      const length = 12 + depth*9 + 10*sample(id, 5);
      const y = (t*speed + sample(id, 7)*height) % (height+50);
      const x = width - (t*speed*.075 + sample(id, 9)*width) % (width+30);
      ctx.moveTo(x, y);
      ctx.lineTo(x + length*wind, y - length);
    }
    ctx.stroke();
  }

  // Water clings and releases at different rates. The trail follows the same
  // spatial path as its bead, even while the bead is slowing down.
  const lanes = Math.ceil(width/43), period = height+180;
  for (let i = 0; i < lanes; i++) {
    const id = seed+i;
    const radius = 2 + sample(id, 13)*3;
    const phase = t*(1.6 + sample(id, 33)) + id;
    const travel = t*(25 + 19*radius) + 23*Math.sin(phase) + sample(id, 17)*period;
    const y = travel % period - 12;
    const x = (i + .18 + .64*sample(id + Math.floor(travel/period), 29)) * width/lanes;
    const length = 32 + sample(id, 23)*86;
    const path = h => x + 2.1*Math.sin(h*.067 + id) + .8*Math.sin(h*.19 + id);
    const cx = path(y), ry = radius * (1.25 + .16*Math.cos(phase));
    const trail = new Path2D();
    trail.moveTo(cx,y);
    for (let j = 1; j <= 24; j++) {
      const h = y - length*j/24;
      trail.lineTo(path(h), h);
    }
    for (const rim of [false,true]) {
      const fade = ctx.createLinearGradient(0,y-length,0,y);
      fade.addColorStop(0, 'transparent');
      fade.addColorStop(1, rim ? 'rgb(255 255 255 / .45)' : 'rgb(0 0 0 / .6)');
      ctx.save();
      if (rim) ctx.translate(radius*.31, 0);
      ctx.strokeStyle = fade;
      ctx.lineWidth = rim ? .85 : radius*.85;
      ctx.stroke(trail);
      ctx.restore();
    }
    const glass = ctx.createLinearGradient(cx-radius*.2,y-ry,cx+radius*.2,y+ry);
    glass.addColorStop(0, 'rgb(0 0 0 / .8)');
    glass.addColorStop(.5, 'rgb(8 24 38 / .85)');
    glass.addColorStop(.85, '#90c7ef');
    glass.addColorStop(1, '#24475f');
    ctx.fillStyle = glass;
    ctx.strokeStyle = 'rgb(4 15 25 / .8)';
    ctx.lineWidth = .65;
    ctx.beginPath();
    ctx.ellipse(cx,y,radius,ry,0,0,Math.PI*2);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = '#e6f5ff';
    ctx.beginPath();
    ctx.arc(cx-radius*.43,y-ry*.48,radius*.16,0,Math.PI*2);
    ctx.fill();
  }
}
