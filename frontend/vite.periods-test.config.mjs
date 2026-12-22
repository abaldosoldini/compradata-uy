export default {
 server: {
  host: '127.0.0.1',
  port: 5174,
  strictPort: true,
  proxy: {
   '/rest/v1/rpc/': {
    target: 'http://127.0.0.1:33001',
    rewrite: path => path.slice('/rest/v1'.length),
   },
  },
 },
};
