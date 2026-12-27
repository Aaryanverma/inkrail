import assert from 'node:assert/strict';
import {getEventListeners} from 'node:events';
import test from 'node:test';
import {mountDeskScene} from '../ui/desk-scene.js';

test('Visible desk scenes pause when the window loses focus', t => {
  let focused = false, nextFrame = 0;
  const frames = new Set();
  const reduced = new EventTarget();
  const element = () => ({style:{}, append(){}, remove(){}, getContext:() => ({clearRect(){}})});
  const browser = {
    window: new EventTarget(),
    document: Object.assign(new EventTarget(), {hidden:false, hasFocus:() => focused, createElement:element}),
    matchMedia: () => reduced,
    IntersectionObserver: class {
      constructor(callback) { this.callback = callback; }
      observe() { this.callback([{isIntersecting:true}]); }
      disconnect() {}
    },
    requestAnimationFrame() {
      frames.add(++nextFrame);
      return nextFrame;
    },
    cancelAnimationFrame: id => frames.delete(id)
  };
  Object.assign(globalThis, browser);
  t.after(() => { for (const key of Object.keys(browser)) delete globalThis[key]; });
  // Hold the hearth load open so we can track restarts without decoding images.
  const loads = t.mock.method(globalThis, 'fetch', () => new Promise(() => {}));
  const rain = mountDeskScene(element(), 'rainyWindow');
  const fire = mountDeskScene(element(), 'fireplace');
  const check = (rainFrames, hearthLoads) => {
    assert.equal(frames.size, rainFrames);
    assert.equal(loads.mock.callCount(), hearthLoads);
  };

  check(0, 0);
  focused = true;
  window.dispatchEvent(new Event('focus'));
  window.dispatchEvent(new Event('focus'));
  check(1, 1);
  focused = false;
  window.dispatchEvent(new Event('blur'));
  check(0, 1);
  for (const hidden of [true, false]) {
    document.hidden = hidden;
    document.dispatchEvent(new Event('visibilitychange'));
    check(0, 1);
  }
  focused = true;
  window.dispatchEvent(new Event('focus'));
  check(1, 2);
  rain.destroy();
  fire.destroy();
  check(0, 2);
  for (const event of ['blur', 'focus']) assert.equal(getEventListeners(window, event).length, 0);
});
