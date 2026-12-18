import { defineConfig } from 'astro/config';
export default defineConfig({
  site: 'https://spdhesel.josuarahn.com',
  output: 'static',
  compressHTML: false,
  devToolbar: {enabled:false}
});
