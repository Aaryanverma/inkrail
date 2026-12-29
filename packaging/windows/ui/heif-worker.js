import {decodeHEIF} from './heif.js';

self.onmessage = async ({data:{bytes, maxPixels, maxSide}}) => {
  try {
    const result = await decodeHEIF(bytes, maxPixels, maxSide);
    self.postMessage(result, result instanceof ImageBitmap ? [result] : []);
  } catch {
    self.postMessage(null);
  }
};
self.postMessage(typeof createImageBitmap === 'function' ? 'ready' : 'unavailable');
