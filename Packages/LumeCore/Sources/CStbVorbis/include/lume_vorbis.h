#ifndef LUME_VORBIS_H
#define LUME_VORBIS_H

typedef struct lume_vorbis lume_vorbis;

/* Streaming Ogg Vorbis decoder, a thin wrapper over stb_vorbis (public domain / MIT). */
lume_vorbis *lume_vorbis_open(const char *path);
int lume_vorbis_channels(lume_vorbis *v);
int lume_vorbis_sample_rate(lume_vorbis *v);
unsigned int lume_vorbis_length_frames(lume_vorbis *v);
/* Reads up to max_frames interleaved float frames. Returns frames read, 0 at end. */
int lume_vorbis_read(lume_vorbis *v, float *interleaved, int max_frames);
void lume_vorbis_close(lume_vorbis *v);

#endif
