import { SaxesParser } from 'saxes';

export interface YouTubeVideo {
  id: string;
  title: string;
  published: string;
}

const feed = 'https://www.youtube.com/feeds/videos.xml?channel_id=UCc2SjI5FP_DR2udtiVKpqWw';

export async function getYouTubeVideos(): Promise<YouTubeVideo[]> {
  if (process.env.NOTION_MOCK === 'true') return [];

  try {
    const response = await fetch(feed, { signal: AbortSignal.timeout(6000) });
    if (!response.ok) return [];

    const videos: YouTubeVideo[] = [];
    const tags: string[] = [];
    let item: YouTubeVideo | undefined;
    const parser = new SaxesParser();

    parser.on('opentag', ({ name }) => {
      tags.push(name);
      if (name === 'entry') item = { id: '', title: '', published: '' };
    });

    function collectText(text: string) {
      if (!item || tags.at(-2) !== 'entry') return;
      switch (tags.at(-1)) {
        case 'yt:videoId': item.id += text; break;
        case 'title': item.title += text; break;
        case 'published': item.published += text; break;
      }
    }

    parser.on('text', collectText);
    parser.on('cdata', collectText);
    parser.on('closetag', ({ name }) => {
      tags.pop();
      if (name !== 'entry' || !item) return;
      item.id = item.id.trim();
      item.title = item.title.trim();
      if (/^[A-Za-z0-9_-]{11}$/.test(item.id) && item.title) videos.push(item);
      item = undefined;
    });

    parser.write(await response.text()).close();
    return videos.slice(0, 12);
  } catch {
    return [];
  }
}
