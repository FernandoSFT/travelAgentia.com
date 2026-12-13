import { useEffect, useState } from 'react';
import { getConsent } from '../../lib/cookieConsent';

interface Props {
  videoId: string;
}

export default function PresentationVideo({ videoId }: Props) {
  const [canPlay, setCanPlay] = useState(false);

  useEffect(() => {
    const sync = () => setCanPlay(getConsent()?.functional ?? false);
    sync();
    window.addEventListener('cookieConsentChange', sync);
    return () => window.removeEventListener('cookieConsentChange', sync);
  }, []);

  return (
    <div className="relative flex aspect-video items-center justify-center overflow-hidden rounded-2xl border border-gold-primary/40 bg-black p-5 text-center shadow-xl">
      {canPlay ? (
        <iframe
          src={`https://www.youtube.com/embed/${videoId}?rel=0`}
          title="Fernando explica cómo funcionan las sesiones de la primera edición"
          className="absolute inset-0 h-full w-full"
          loading="lazy"
          allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
          allowFullScreen
          referrerPolicy="strict-origin-when-cross-origin"
        />
      ) : (
        <div>
          <p className="mb-3 text-sm text-gray-200">Al cargar el vídeo se establece una conexión con YouTube.</p>
          <button type="button" className="btn-secondary" onClick={() => setCanPlay(true)}>
            Cargar vídeo de YouTube
          </button>
        </div>
      )}
    </div>
  );
}
