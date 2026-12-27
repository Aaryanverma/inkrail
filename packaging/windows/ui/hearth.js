// Frame sheets let the two flames and coals advance independently with no
// decoder seeks. Only visible hearths keep the decoded images and clock alive.
const width=256, height=240;
const viewers=new Set();
let pending=null, animation=null;

function surface() {
  const canvas=document.createElement('canvas');
  canvas.width=width;
  canvas.height=height;
  return canvas.getContext('2d');
}

function mask(weight) {
  const ctx=surface();
  const image=ctx.createImageData(width,height);
  for (let y=0;y<height;y++) {
    for (let x=0;x<width;x++) {
      image.data[(y*width+x)*4+3]=255*weight((x+.5)*512/width,(y+.5)*480/height);
    }
  }
  ctx.putImageData(image,0,0);
  return ctx.canvas;
}

function ramp(t) {
  t=Math.max(0,Math.min(1,t));
  return t*t*(3-2*t);
}

async function sheet(number) {
  const image=new Image();
  image.src=new URL('./assets/desk-fire-'+number+'.webp',import.meta.url).href;
  await image.decode();
  if (image.naturalWidth!==10*width || image.naturalHeight!==10*height) throw Error('Invalid hearth frames');
  return image;
}

// Each shade sample spans four frames. Fade on the flame clock so the
// compositor doesn't need to redraw the room between frames.
export function hearthShade(edits,frame) {
  const index=frame*10+9;
  const previous=edits[(index+edits.length-40)%edits.length];
  return (previous+(edits[index]-previous)*(frame%4)/4)/100;
}

async function loadHearth() {
  const response=await fetch(new URL('./assets/desk-hearth.bin',import.meta.url));
  if (!response.ok) throw Error('Missing hearth timing');
  const edits=new Uint8Array(await response.arrayBuffer());
  if (!edits.length || edits.length%40) throw Error('Invalid hearth timing');
  const sheets=await Promise.all([sheet(1),sheet(2)]);
  const result=surface(), layer=surface();
  // Soft joins follow the stationary logs. Draw the upper flame last.
  const top=mask((x,y)=>ramp((314-.46*x-y)/33)*ramp((351-x)/61));
  const right=mask((x,y)=>ramp((x-256-.22*(y-184))/39));
  function draw(ctx,index) {
    ctx.drawImage(sheets[Math.floor(index/100)],index%10*width,Math.floor(index/10)%10*height,
      width,height,0,0,width,height);
  }
  function region(offset,matte) {
    const ctx=matte ? layer : result;
    draw(ctx,edits[offset]);
    const blend=edits[offset+2];
    if (blend) {
      ctx.globalAlpha=blend/255;
      draw(ctx,edits[offset+1]);
      ctx.globalAlpha=1;
    }
    if (matte) {
      ctx.globalCompositeOperation='destination-in';
      ctx.drawImage(matte,0,0);
      ctx.globalCompositeOperation='source-over';
      result.drawImage(ctx.canvas,0,0);
    }
  }
  const start=performance.now(), first=4*Math.floor(Math.random()*edits.length/40);
  let last=-1;
  return now=>{
    const frame=(first+Math.floor(Math.max(0,now-start)*.024))%(edits.length/10);
    if (frame===last) return;
    last=frame;
    const offset=frame*10;
    region(offset+6,null);
    region(offset+3,right);
    region(offset,top);
    const shade=hearthShade(edits,frame);
    for (const view of viewers) {
      view.context.drawImage(result.canvas,0,0);
      view.shadow.style.opacity=shade;
    }
  };
}

export function watchHearth(canvas,shadow) {
  canvas.width=width;
  canvas.height=height;
  // Keep the large gradient composited only while the hearth is playing.
  shadow.style.willChange='opacity';
  const view={context:canvas.getContext('2d'),shadow};
  viewers.add(view);
  if (!pending) {
    const loading=pending=loadHearth();
    loading.then(render=>{
      if (loading!==pending) return;
      const tick=now=>{
        render(now);
        animation=requestAnimationFrame(tick);
      };
      animation=requestAnimationFrame(tick);
    }).catch(()=>{}); // The still behind the transparent canvas remains visible.
  }
  return ()=>{
    viewers.delete(view);
    view.context.clearRect(0,0,width,height);
    shadow.style.opacity=0;
    shadow.style.willChange='';
    if (!viewers.size) {
      cancelAnimationFrame(animation);
      animation=pending=null;
    }
  };
}
