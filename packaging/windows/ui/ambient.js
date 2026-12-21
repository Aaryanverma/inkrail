export const ambientSounds = [
  ['rain','Rain'], ['ocean','Ocean'], ['fire','Fire'],
  ['train','Train'], ['rain-on-roof','Rain on roof'], ['quiet-night','Quiet night']
];

// One local loop at a time, independent of the mechanical keys.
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

  stop() {
    const playing=this.current;
    if (!playing) return;
    this.current=null;
    playing.request.abort();
    playing.source?.stop();
    playing.context.close().catch(()=>{});
    this.changed();
  }

  async toggle(settings) {
    return this.active ? this.stop() : this.play(settings);
  }

  async play({ambientSound,ambientVolume}) {
    if (!ambientVolume) return this.stop();
    // Re-selecting a scene keeps its running (or still decoding) loop intact.
    if (this.current?.sound===ambientSound) return;
    this.stop();
    const playing=this.current={sound:ambientSound,request:new AbortController(),volume:ambientVolume};
    try {
      // Start the audio context in the user gesture. A stopped load must
      // never start later, even if decoding was already in progress.
      const context=playing.context=new AudioContext();
      this.changed();
      if (context.state==='suspended') await context.resume();
      const url=new URL('./assets/ambient-'+ambientSound+'.wav',import.meta.url);
      const response=await fetch(url,{signal:playing.request.signal});
      if (!response.ok) throw Error('Missing ambient sound');
      const buffer=await context.decodeAudioData(await response.arrayBuffer());
      if (this.current!==playing) return;
      const gain=context.createGain();
      playing.level=gain.gain;
      const now=context.currentTime;
      playing.level.setValueAtTime(0,now);
      playing.level.linearRampToValueAtTime(playing.volume,now+.15);
      const source=playing.source=context.createBufferSource();
      source.loop=true;
      source.buffer=buffer;
      source.connect(gain).connect(context.destination);
      source.start();
    } catch {
      if (this.current!==playing) return;
      this.current=null;
      playing.context?.close().catch(()=>{});
      this.changed('Couldn’t play this sound. Check your audio device or try a different sound.');
    }
  }
}
