import createDecoder from './vendor/libheif/libheif.js';

// Read the primary still only. libheif applies the container's crop, rotation
// and mirror properties before exposing the interleaved RGB pixels.
export async function decodeHEIF(bytes, maxPixels, maxSide) {
  const heif = createDecoder();
  const context = heif.heif_context_alloc();
  if (!context) return null;
  let handle, image;
  try {
    // Limit internal images too, before applying a potentially much smaller
    // display crop. This C binding takes the native context pointer and a
    // side length whose square bounds the number of pixels.
    heif.heif_context_set_maximum_image_size_limit(context.$$.ptr, Math.ceil(Math.sqrt(maxPixels)));
    const result = heif.heif_context_read_from_memory(context, bytes);
    if (result.code !== heif.heif_error_Ok) return null;
    const primary = heif.heif_context_get_primary_image_handle(context);
    if (!primary || primary.code) return null;
    handle = primary;
    const width = heif.heif_image_handle_get_width(handle);
    const height = heif.heif_image_handle_get_height(handle);
    if (width <= 0 || height <= 0) return null;
    if (width * height > maxPixels) return {tooLarge:true};

    const decoded = heif.heif_js_decode_image2(handle, heif.heif_colorspace_RGB, heif.heif_chroma_interleaved_RGBA);
    if (!decoded?.image) return null;
    image = decoded.image;
    const plane = decoded.channels.find(channel => channel.id === heif.heif_channel_interleaved);
    if (!plane || plane.width !== width || plane.height !== height ||
        plane.stride < width * 4 || plane.stride % 4 || plane.data.length < plane.stride * height) return null;

    // Use the padded row width for the view into WASM memory and the actual
    // photo width for the crop. Only the small square crosses to the desk.
    const pixels = new Uint8ClampedArray(plane.data.buffer, plane.data.byteOffset, plane.stride * height);
    const source = new ImageData(pixels, plane.stride / 4, height);
    const side = Math.min(width, height);
    const size = Math.min(maxSide, side);
    return await createImageBitmap(source, Math.floor((width-side)/2), Math.floor((height-side)/2), side, side,
      {resizeWidth:size, resizeHeight:size, resizeQuality:'high'});
  } finally {
    if (image) heif.heif_image_release(image);
    if (handle) heif.heif_image_handle_release(handle);
    heif.heif_context_free(context);
  }
}
