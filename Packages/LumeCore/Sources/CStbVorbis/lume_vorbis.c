#include <stdlib.h>
#include "stb_vorbis.c"
#include "lume_vorbis.h"

struct lume_vorbis {
    stb_vorbis *handle;
    stb_vorbis_info info;
};

lume_vorbis *lume_vorbis_open(const char *path) {
    int error = 0;
    stb_vorbis *handle = stb_vorbis_open_filename(path, &error, NULL);
    if (!handle) return NULL;
    lume_vorbis *v = (lume_vorbis *)malloc(sizeof(lume_vorbis));
    if (!v) { stb_vorbis_close(handle); return NULL; }
    v->handle = handle;
    v->info = stb_vorbis_get_info(handle);
    return v;
}

int lume_vorbis_channels(lume_vorbis *v) { return v->info.channels; }
int lume_vorbis_sample_rate(lume_vorbis *v) { return (int)v->info.sample_rate; }
unsigned int lume_vorbis_length_frames(lume_vorbis *v) { return stb_vorbis_stream_length_in_samples(v->handle); }

int lume_vorbis_read(lume_vorbis *v, float *interleaved, int max_frames) {
    return stb_vorbis_get_samples_float_interleaved(v->handle, v->info.channels, interleaved, max_frames * v->info.channels);
}

void lume_vorbis_close(lume_vorbis *v) {
    if (!v) return;
    stb_vorbis_close(v->handle);
    free(v);
}
