import { readFileSync } from 'node:fs';
import path from 'node:path';

const publicPath = (...segments) =>
  path.join(process.cwd(), 'public', ...segments);

describe('Mogadra Chat PWA identity', () => {
  const manifest = JSON.parse(
    readFileSync(publicPath('manifest.json'), 'utf8')
  );

  it('has a stable, independent application identity', () => {
    expect(manifest).toMatchObject({
      id: '/mogadra-chat',
      name: 'Mogadra Chat',
      short_name: 'Mogadra Chat',
      start_url: '/',
      scope: '/',
      display: 'standalone',
    });
  });

  it('declares complete any and maskable icon sets', () => {
    expect(manifest.icons).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          src: '/mogadra-chat-icon-192.png',
          sizes: '192x192',
          purpose: 'any',
        }),
        expect.objectContaining({
          src: '/mogadra-chat-icon-512.png',
          sizes: '512x512',
          purpose: 'any',
        }),
        expect.objectContaining({
          src: '/mogadra-chat-maskable-192.png',
          sizes: '192x192',
          purpose: 'maskable',
        }),
        expect.objectContaining({
          src: '/mogadra-chat-maskable-512.png',
          sizes: '512x512',
          purpose: 'maskable',
        }),
      ])
    );

    manifest.icons.forEach(icon => {
      const image = readFileSync(publicPath(icon.src.slice(1)));
      const [expectedWidth, expectedHeight] = icon.sizes.split('x').map(Number);

      expect(image.subarray(0, 8)).toEqual(
        Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])
      );
      expect([image.readUInt32BE(16), image.readUInt32BE(20)]).toEqual([
        expectedWidth,
        expectedHeight,
      ]);
    });
  });

  it('keeps push notifications without caching authenticated responses', () => {
    const serviceWorker = readFileSync(publicPath('sw.js'), 'utf8');

    expect(serviceWorker).toContain("self.addEventListener('push'");
    expect(serviceWorker).toContain(
      "self.addEventListener('notificationclick'"
    );
    expect(serviceWorker).not.toContain("self.addEventListener('fetch'");
    expect(serviceWorker).not.toContain('caches.open');
  });

  it('keeps a branded favicon attention state for unread activity', () => {
    ['16x16', '32x32', '96x96'].forEach(size => {
      const favicon = readFileSync(publicPath(`favicon-${size}.png`));
      const badgedFavicon = readFileSync(
        publicPath(`favicon-badge-${size}.png`)
      );

      expect(badgedFavicon).not.toEqual(favicon);
    });
  });

  it('uses the Mogadra Chat identity in dashboard and error-page heads', () => {
    const dashboardLayout = readFileSync(
      path.join(process.cwd(), 'app/views/layouts/vueapp.html.erb'),
      'utf8'
    );

    expect(dashboardLayout).toContain('href="/manifest.json"');
    expect(dashboardLayout).toContain('href="/favicon.ico"');
    expect(dashboardLayout).toContain('href="/apple-icon-180x180.png"');
    expect(dashboardLayout).toContain('href="/mogadra-chat-icon-512.png"');

    ['404', '422', '500'].forEach(status => {
      const errorPage = readFileSync(publicPath(`${status}.html`), 'utf8');
      expect(errorPage).toContain('href="/favicon.ico"');
      expect(errorPage).toContain('href="/manifest.json"');
    });
  });
});
