// The recording plays once it is on screen, never with Reduce Motion. Its controls pause it.
const video = document.querySelector('video');
if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
  new IntersectionObserver(([entry], watcher) => {
    if (!entry.isIntersecting) return;
    watcher.disconnect();
    video.play().catch(() => {}); // refused (Low Power Mode): the play button is still there
  }, { threshold: 0.5 }).observe(video);
}
