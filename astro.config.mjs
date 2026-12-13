import { defineConfig } from 'astro/config';
import react from '@astrojs/react';
import sitemap from '@astrojs/sitemap';

import { loadEnv } from 'vite';
import { getLeadWebhook } from './src/lib/leadWebhook';
import { isIndexable, redirects } from './src/lib/siteRoutes';

const env = { ...loadEnv('production', process.cwd(), ''), ...process.env };
const isPreviewBuild = env.PUBLIC_PREVIEW === 'true';
const isMockBuild = env.NOTION_MOCK === 'true';

// https://astro.build/config
export default defineConfig({
  // Preview builds must not generate production sitemap URLs.
  ...(isPreviewBuild ? {} : { site: 'https://travelagentia.com/' }),
  integrations: [
    react(),
    {
      name: 'travelagentia-production-config',
      hooks: {
        'astro:config:setup': ({ command }) => {
          if (command !== 'build' || isPreviewBuild || isMockBuild) return;
          const missing = ['PUBLIC_N8N_WEBHOOK', 'PUBLIC_N8N_COURSE_WEBHOOK']
            .filter(name => !getLeadWebhook(env[name]));
          if (!env.NOTION_TOKEN?.trim() || env.NOTION_TOKEN.includes('dummy')) missing.push('NOTION_TOKEN');
          if (missing.length) {
            throw new Error('Configura estas variables para compilar en producción: ' + missing.join(', '));
          }
        },
      },
    },
    ...(!isPreviewBuild
      ? [sitemap({
          filter: (page) => isIndexable(new URL(page).pathname),
        })]
      : []),
  ],
  redirects,
});
