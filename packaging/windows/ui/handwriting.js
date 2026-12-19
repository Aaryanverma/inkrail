// Shared by the writing desk, font picker and letter exports.
export const handwritingFonts = Object.freeze({
  caveat: {family: 'Caveat', file: 'Caveat.ttf'},
  kalam: {family: 'Kalam', file: 'Kalam-Regular.ttf'},
  laBelleAurore: {family: 'La Belle Aurore', file: 'LaBelleAurore.ttf'},
  ooohBaby: {family: 'Oooh Baby', file: 'OoohBaby-Regular.ttf'}
});

export const isHandwriting = id => Object.hasOwn(handwritingFonts, id);

// Keep joined strokes and contextual alternates in a single shaped run.
export const usesWornInk = settings => settings.wornInk !== false && !isHandwriting(settings.writingFont);
