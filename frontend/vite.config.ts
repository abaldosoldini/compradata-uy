import { defineConfig, loadEnv } from 'vite';

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, '.', '');

  return {
    server: {
      proxy: {
        '/api-local': {
          target: env.DEV_API_TARGET,
          changeOrigin: true,
          secure: true,
          rewrite: path => path.replace(/^\/api-local/, ''),
        },
      },
    },
  };
});
