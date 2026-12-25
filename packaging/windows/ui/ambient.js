export const ambientSounds = [
  ['rain','Rain'], ['ocean','Ocean'], ['fire','Fire'],
  ['train','Train'], ['rain-on-roof','Rain on roof'], ['quiet-night','Quiet night']
];

const between=([low,high])=>low+Math.random()*(high-low);
const fadeIn=Float32Array.from({length:65},(_,i)=>Math.sin(i*Math.PI/128));
const fadeOut=fadeIn.slice().reverse();

// Visit every recording before refilling the bag. Avoid a repeat across refills.
function regionPicker(regions) {
  let bag=[], last;
  return ()=>{
    if (!bag.length) bag=regions.slice();
    let i=Math.floor(Math.random()*bag.length);
    if (bag.length>1 && bag[i]===last) {
      i=(i+1+Math.floor(Math.random()*(bag.length-1)))%bag.length;
    }
    last=bag.splice(i,1)[0];
    return last;
  };
}

// The WAV holds separate textures and whole events. All voices share one
// decoded buffer. Web Audio owns the timing, including the equal-power fades.
export function scheduleAmbience(context,buffer,layers,destination) {
  const start=context.currentTime+.03;
  const tracks=layers.map(layer=>({
    layer, pick:regionPicker(layer.regions), count:0, at:start+(layer.delay ? between(layer.delay) : 0)
  }));
  const swell=context.createGain();
  swell.connect(destination);
  swell.gain.setValueAtTime(1,start);
  let crest=start;

  return seconds=>{
    const now=context.currentTime, horizon=now+seconds;
    while (crest<horizon) {
      crest=Math.max(crest,now)+between([30,90]);
      swell.gain.linearRampToValueAtTime(between([.9,1.1]),crest);
    }
    for (const track of tracks) {
      const {layer}=track;
      // After a prolonged sleep, don't play all the missed events at once.
      if (track.at<now) track.at=now+.03;
      while (track.at<horizon) {
        const region=track.pick();
        const [from,to]=region;
        const duration=layer.duration ? between(layer.duration) : to-from;
        const range=to-from-duration;
        let offset=from+Math.random()*range;
        // Consecutive windows in a single long bed should start far enough apart.
        if (region===track.region && Math.abs(offset-track.offset)<range/6) {
          offset=from+(offset-from+range/2)%range;
        }
        track.region=region;
        track.offset=offset;
        const step=layer.interval ? between(layer.interval) : duration-layer.fade;
        if (!(step>0)) throw Error('Invalid ambient timing');
        const source=context.createBufferSource(), envelope=context.createGain();
        source.buffer=buffer;
        source.connect(envelope).connect(swell);
        const gain=between(layer.gain);
        if (layer.fade) {
          envelope.gain.setValueCurveAtTime(fadeIn.map(v=>v*gain),track.at,layer.fade);
          envelope.gain.setValueCurveAtTime(fadeOut.map(v=>v*gain),track.at+duration-layer.fade,layer.fade);
        } else envelope.gain.value=gain;
        source.onended=()=>{source.disconnect();envelope.disconnect();};
        source.start(track.at,offset,duration);
        track.at+=step;
        if (layer.rest && ++track.count%layer.regions.length===0) track.at+=between(layer.rest);
      }
    }
  };
}

// One local scene at a time, independent of the mechanical keys.
export class AmbientPlayer {
  current=null;

  constructor(changed) {
    this.changed=changed;
  }

  get active() { return this.current!==null; }

  setVolume(value) {
    const playing=this.current;
    if (!playing) return;
    playing.volume=value;
    if (playing.level) {
      const now=playing.context.currentTime;
      playing.level.cancelScheduledValues(now);
      playing.level.setTargetAtTime(value,now,.01);
    }
  }

  stop(error) {
    const playing=this.current;
    if (!playing) return;
    this.current=null;
    playing.request.abort();
    clearInterval(playing.timer);
    playing.context?.close().catch(()=>{});
    this.changed(error);
  }

  async toggle(settings) {
    return this.active ? this.stop() : this.play(settings);
  }

  async play({ambientSound,ambientVolume}) {
    if (!ambientVolume) return this.stop();
    // Re-selecting a scene keeps its running (or still decoding) mix intact.
    if (this.current?.sound===ambientSound) return;
    this.stop();
    const playing=this.current={sound:ambientSound,request:new AbortController(),volume:ambientVolume};
    const failed=()=>{
      if (this.current===playing) this.stop('Couldn’t play this sound. Check your audio device or try a different sound.');
    };
    try {
      // Start the audio context in the user gesture. A stopped load must
      // never start later, even if decoding was already in progress.
      const context=playing.context=new AudioContext();
      this.changed();
      if (context.state==='suspended') await context.resume();
      const {signal}=playing.request;
      const [audio,manifest]=await Promise.all(['ambient-'+ambientSound+'.wav','ambient-scenes.json']
        .map(file=>fetch(new URL('./assets/'+file,import.meta.url),{signal})));
      if (!audio.ok || !manifest.ok) throw Error('Missing ambient sound');
      const scenes=await manifest.json();
      const buffer=await context.decodeAudioData(await audio.arrayBuffer());
      if (this.current!==playing) return;
      const gain=context.createGain();
      gain.connect(context.destination);
      playing.level=gain.gain;
      const now=context.currentTime;
      playing.level.setValueAtTime(0,now);
      playing.level.linearRampToValueAtTime(playing.volume,now+.15);
      const fill=scheduleAmbience(context,buffer,scenes[ambientSound],gain);
      // Keep a longer queue while hidden, when browser timers can be throttled
      // to once a minute. Closing the context stops every queued voice.
      const refresh=()=>{
        if (signal.aborted) return;
        try { fill(document.hidden ? 75 : 12); } catch { failed(); }
      };
      playing.timer=setInterval(refresh,4000);
      document.addEventListener('visibilitychange',refresh,{signal});
      refresh();
    } catch { failed(); }
  }
}
