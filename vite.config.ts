import { defineConfig } from 'vite'

// Relative asset paths, so the build also loads from inside an iOS web view.
export default defineConfig({ base: './', assetsInclude: ['**/*.wasm'] })
