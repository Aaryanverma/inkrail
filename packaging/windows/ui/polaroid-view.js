import {readLocalImage} from './image-input.js';
import {maximumBytes, maximumDimension, normalizePolaroids} from './polaroid.js';

// Keep only the square print. Drawing onto fresh canvas pixels discards
// everything outside the crop, the file name and the camera's metadata.
export function readPolaroid(file) {
  return readLocalImage(file, image => {
    const width = image.naturalWidth ?? image.width;
    const height = image.naturalHeight ?? image.height;
    const side = Math.min(width, height);
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = Math.min(maximumDimension, side);
    const context = canvas.getContext('2d');
    context.fillStyle = 'white';
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.imageSmoothingQuality = 'high';
    context.drawImage(image, (width-side)/2, (height-side)/2, side, side, 0, 0, canvas.width, canvas.height);
    for (const quality of [.86, .72, .55, .38]) {
      const jpeg = canvas.toDataURL('image/jpeg', quality).split(',')[1];
      if (!jpeg || jpeg.length > Math.ceil(maximumBytes / 3) * 4) continue;
      const [photo] = normalizePolaroids([{sheet:0, jpeg, caption:''}]);
      if (photo) return photo;
    }
    throw new Error('This photo could not be prepared. Try a different image.');
  }, {heifMaxSide:maximumDimension});
}

export function drawPolaroid(photo) {
  const card = document.createElement('figure');
  card.className = 'ink-polaroid';
  const image = document.createElement('img');
  image.draggable = false;
  image.alt = 'Polaroid';
  image.src = 'data:image/jpeg;base64,' + photo.jpeg;
  const caption = document.createElement('figcaption');
  caption.dir = 'auto';
  caption.textContent = photo.caption;
  card.append(image, caption);
  return card;
}

// A row rolls with the paper and stays together across print page breaks.
export function polaroidRows(photos) {
  const rows = document.createDocumentFragment();
  for (let i = 0; i < photos.length; i += 2) {
    const row = document.createElement('div');
    row.className = 'ink-polaroid-row';
    row.append(...photos.slice(i, i + 2).map(drawPolaroid));
    rows.append(row);
  }
  return rows;
}
