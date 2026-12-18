import { defineConfig } from 'astro/config';
export default defineConfig({
  site: 'https://www.spd-hesel.de',
  output: 'static',
  compressHTML: false,
  devToolbar: {enabled:false}
});
