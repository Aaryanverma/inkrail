// Use the official locked cover, including audio priming, retry animation and
// keyboard behavior. Only the Pages reader handles the untrusted payload.
// A one-use MessagePort binds each reply to the right attempt, even if the
// user cancels and starts again while PBKDF2 or asset loading is in progress.
export function readerCover(template, origin) {
  const payload = /\/\/ Begin standalone payload[\s\S]*?\/\/ End standalone payload/;
  const decryption = /\/\/ Begin standalone decryption[\s\S]*?\/\/ End standalone decryption/;
  if (!payload.test(template) || !decryption.test(template)) throw new Error('Unsupported cover template.');
  return template.replace(' autofocus>', '>').replace('__INKRAIL_ENCRYPTED__', 'null').replace(payload, '').replace(decryption, () => `
      const channel = new MessageChannel();
      const response = new Promise(resolve => {
        channel.port1.onmessage = event => resolve(event.data);
      });
      window.parent.postMessage({type:'inkrail:unlock', password:password.value},
        ${JSON.stringify(origin)}, [channel.port2]);
      letter = await response;
      // The reader may finish after Cancel. Confirm this attempt is still live
      // on the same port before the reader exposes any sharing controls.
      if (letter) channel.port1.postMessage(pending === attempt);
      channel.port1.close();
      if (pending !== attempt) return;
      if (!letter) throw new Error();
  `);
}
