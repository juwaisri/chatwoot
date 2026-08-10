import { defineConfig } from 'vite';
import ruby from 'vite-plugin-ruby';
import vue from '@vitejs/plugin-vue';
import { aliases, vueOptions } from './vite.shared';
import yaml from '@rollup/plugin-yaml';

const dashboardManualChunks = (id: string) => {
  const normalizedId = id.replace(/\\/g, '/');

  // DashboardIcon is registered globally and also used by most lazy routes.
  // Without an explicit boundary Rollup merges unrelated shared modules into
  // that eagerly loaded chunk, including voice, monitoring, and dashboard
  // state. The resulting 13+ MB file blocks even the login screen.
  if (normalizedId.includes('/app/javascript/shared/components/FluentIcon/')) {
    return 'dashboard-icons';
  }

  if (
    normalizedId.includes('/node_modules/@sentry/') ||
    normalizedId.includes('/node_modules/@sentry-internal/')
  ) {
    return 'vendor-monitoring';
  }

  if (
    normalizedId.includes('/node_modules/@vueuse/') ||
    normalizedId.includes('/node_modules/pinia/')
  ) {
    return 'vendor-vue-utilities';
  }

  return undefined;
};

export default defineConfig({
  plugins: [ruby(), vue(vueOptions), yaml()],
  css: {
    preprocessorOptions: {
      scss: {
        api: 'modern-compiler',
      },
    },
  },
  resolve: { alias: aliases },
  build: {
    rollupOptions: {
      output: {
        manualChunks: dashboardManualChunks,
      },
    },
  },
});
