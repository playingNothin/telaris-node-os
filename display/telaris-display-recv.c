/*
 * telaris-display-recv — Telaris Node OS network display receiver
 *
 * Connects to the H.264/MPEG-TS stream produced by telaris-display-master
 * on the Linux Mint machine, decodes it with FFmpeg and presents it
 * fullscreen with SDL2 (KMSDRM on the bare console, X11/Wayland when a
 * graphical session is present for testing).
 *
 * Usage:
 *   telaris-display-recv --host 192.168.1.10 [--port 5000]
 *                        [--fullscreen] [--window WxH] [--once]
 *                        [--bitrate-stats]
 *
 * Exit codes: 0 = clean shutdown (SIGINT/SIGTERM), 1 = fatal error.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libswscale/swscale.h>

#include <SDL.h>

#include <fcntl.h>
#include <linux/fb.h>
#include <sys/ioctl.h>
#include <sys/mman.h>

typedef struct {
	const char *host;
	int port;
	int fullscreen;
	int window_w;
	int window_h;
	int once;
	int stats;
	const char *fbdev;   /* non-NULL: write frames directly to this fb device */
} Options;

static volatile sig_atomic_t g_quit = 0;

static void on_signal(int sig)
{
	(void)sig;
	g_quit = 1;
}

static void usage(void)
{
	fprintf(stderr,
		"telaris-display-recv — Telaris network display receiver\n"
		"usage: telaris-display-recv --host HOST [--port 5000] [--fullscreen]\n"
		"                            [--window WxH] [--once] [--stats]\n");
}

static double now_seconds(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}

/* Open the TCP stream and return an initialized demuxer + decoder. */
static int open_stream(const Options *o, AVFormatContext **fmt_out,
		       AVCodecContext **dec_out, int *stream_index_out)
{
	char url[512];
	AVFormatContext *fmt = NULL;
	AVCodecContext *dec = NULL;
	const AVCodec *codec = NULL;
	AVDictionary *opts = NULL;
	int vidx = -1, ret;

	snprintf(url, sizeof(url), "tcp://%s:%d", o->host, o->port);

	/* Low-latency demuxer settings: don't wait for a large probe. */
	av_dict_set(&opts, "fflags", "nobuffer", 0);
	av_dict_set(&opts, "probesize", "32768", 0);
	av_dict_set(&opts, "analyzeduration", "0", 0);
	av_dict_set(&opts, "rw_timeout", "15000000", 0); /* 15s I/O timeout */

	ret = avformat_open_input(&fmt, url, NULL, &opts);
	av_dict_free(&opts);
	if (ret < 0) {
		char err[128];
		av_strerror(ret, err, sizeof(err));
		fprintf(stderr, "telaris-display-recv: connect %s: %s\n", url, err);
		return -1;
	}

	ret = avformat_find_stream_info(fmt, NULL);
	if (ret < 0) {
		fprintf(stderr, "telaris-display-recv: no stream info\n");
		avformat_close_input(&fmt);
		return -1;
	}

	for (unsigned i = 0; i < fmt->nb_streams; i++) {
		if (fmt->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_VIDEO) {
			vidx = (int)i;
			break;
		}
	}
	if (vidx < 0) {
		fprintf(stderr, "telaris-display-recv: stream has no video\n");
		avformat_close_input(&fmt);
		return -1;
	}

	codec = avcodec_find_decoder(fmt->streams[vidx]->codecpar->codec_id);
	if (!codec) {
		fprintf(stderr, "telaris-display-recv: unsupported codec\n");
		avformat_close_input(&fmt);
		return -1;
	}

	dec = avcodec_alloc_context3(codec);
	if (!dec) {
		avformat_close_input(&fmt);
		return -1;
	}
	if (avcodec_parameters_to_context(dec, fmt->streams[vidx]->codecpar) < 0) {
		avcodec_free_context(&dec);
		avformat_close_input(&fmt);
		return -1;
	}
	dec->flags |= AV_CODEC_FLAG_LOW_DELAY;
	dec->flags2 |= AV_CODEC_FLAG2_FAST;
	dec->thread_count = 0; /* let FFmpeg pick a thread count */

	if (avcodec_open2(dec, codec, NULL) < 0) {
		fprintf(stderr, "telaris-display-recv: cannot open decoder\n");
		avcodec_free_context(&dec);
		avformat_close_input(&fmt);
		return -1;
	}

	*fmt_out = fmt;
	*dec_out = dec;
	*stream_index_out = vidx;
	return 0;
}

/* Presentation state: window, renderer, texture and pixel conversion. */
typedef struct {
	SDL_Window *win;
	SDL_Renderer *ren;
	SDL_Texture *tex;
	struct SwsContext *sws;
	uint8_t *rgb;
	int w, h;
	/* fbdev presentation (used when SDL/KMSDRM is unavailable) */
	int is_fb;
	int fb_fd;
	uint8_t *fb_mem;
	size_t fb_size;
	int fb_stride;
} Display;

static int display_init(Display *d, const Options *o, int w, int h)
{
	unsigned flags = SDL_WINDOW_SHOWN | SDL_WINDOW_RESIZABLE;

	if (o->fullscreen)
		flags = SDL_WINDOW_SHOWN | SDL_WINDOW_FULLSCREEN_DESKTOP;

	d->win = SDL_CreateWindow("Telaris Node OS", SDL_WINDOWPOS_UNDEFINED,
				  SDL_WINDOWPOS_UNDEFINED, w, h, flags);
	if (!d->win) {
		fprintf(stderr, "telaris-display-recv: SDL window: %s\n", SDL_GetError());
		return -1;
	}

	d->ren = SDL_CreateRenderer(d->win, -1,
				    SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
	if (!d->ren)
		d->ren = SDL_CreateRenderer(d->win, -1, SDL_RENDERER_SOFTWARE);
	if (!d->ren) {
		fprintf(stderr, "telaris-display-recv: SDL renderer: %s\n", SDL_GetError());
		return -1;
	}

	d->w = w;
	d->h = h;
	d->tex = SDL_CreateTexture(d->ren, SDL_PIXELFORMAT_BGRA32,
				   SDL_TEXTUREACCESS_STREAMING, w, h);
	if (!d->tex) {
		fprintf(stderr, "telaris-display-recv: SDL texture: %s\n", SDL_GetError());
		return -1;
	}
	d->rgb = malloc((size_t)w * h * 4);
	if (!d->rgb)
		return -1;
	d->sws = sws_getContext(w, h, AV_PIX_FMT_YUV420P, w, h,
				AV_PIX_FMT_BGRA, SWS_BILINEAR, NULL, NULL, NULL);
	if (!d->sws)
		return -1;
	return 0;
}

static int display_init_fb(Display *d, const char *path)
{
	struct fb_var_screeninfo vinfo;
	struct fb_fix_screeninfo finfo;

	d->fb_fd = open(path, O_RDWR);
	if (d->fb_fd < 0) {
		fprintf(stderr, "telaris-display-recv: open %s: %s\n", path, strerror(errno));
		return -1;
	}
	if (ioctl(d->fb_fd, FBIOGET_VSCREENINFO, &vinfo) < 0 ||
	    ioctl(d->fb_fd, FBIOGET_FSCREENINFO, &finfo) < 0) {
		fprintf(stderr, "telaris-display-recv: fb ioctl: %s\n", strerror(errno));
		close(d->fb_fd);
		return -1;
	}
	d->w = (int)vinfo.xres;
	d->h = (int)vinfo.yres;
	d->fb_stride = (int)finfo.line_length;
	d->fb_size = (size_t)finfo.line_length * vinfo.yres;
	d->fb_mem = mmap(NULL, d->fb_size, PROT_READ | PROT_WRITE, MAP_SHARED, d->fb_fd, 0);
	if (d->fb_mem == MAP_FAILED) {
		fprintf(stderr, "telaris-display-recv: mmap %s: %s\n", path, strerror(errno));
		close(d->fb_fd);
		return -1;
	}
	d->is_fb = 1;
	d->rgb = malloc((size_t)d->w * d->h * 4);
	if (!d->rgb)
		return -1;
	d->sws = sws_getContext(d->w, d->h, AV_PIX_FMT_YUV420P, d->w, d->h,
				AV_PIX_FMT_BGRA, SWS_BILINEAR, NULL, NULL, NULL);
	if (!d->sws)
		return -1;
	fprintf(stderr, "telaris-display-recv: fbdev %s %dx%d stride %d\n",
		path, d->w, d->h, d->fb_stride);
	return 0;
}

static void display_resize(Display *d, int w, int h)
{
	if (d->is_fb)
		return; /* fbdev output is a fixed size; sws_scale adapts the frame */
	if (w == d->w && h == d->h)
		return;
	SDL_DestroyTexture(d->tex);
	d->tex = SDL_CreateTexture(d->ren, SDL_PIXELFORMAT_BGRA32,
				   SDL_TEXTUREACCESS_STREAMING, w, h);
	free(d->rgb);
	d->rgb = malloc((size_t)w * h * 4);
	sws_freeContext(d->sws);
	d->sws = sws_getContext(w, h, AV_PIX_FMT_YUV420P, w, h,
				AV_PIX_FMT_BGRA, SWS_BILINEAR, NULL, NULL, NULL);
	d->w = w;
	d->h = h;
}

static void display_show(Display *d, const AVFrame *frame)
{
	uint8_t *dst[4] = { d->rgb, NULL, NULL, NULL };
	int dst_ls[4] = { d->w * 4, 0, 0, 0 };

	if (!frame->data[0] || !frame->data[1] || !frame->data[2])
		return;

	sws_scale(d->sws, (const uint8_t *const *)frame->data, frame->linesize,
		  0, d->h, dst, dst_ls);

	if (d->is_fb) {
		int y;
		for (y = 0; y < d->h; y++)
			memcpy(d->fb_mem + (size_t)y * d->fb_stride,
			       d->rgb + (size_t)y * d->w * 4, (size_t)d->w * 4);
		return;
	}

	SDL_UpdateTexture(d->tex, NULL, d->rgb, d->w * 4);
	SDL_RenderClear(d->ren);
	SDL_RenderCopy(d->ren, d->tex, NULL, NULL);
	SDL_RenderPresent(d->ren);
}

static void display_destroy(Display *d)
{
	if (d->is_fb) {
		if (d->fb_mem && d->fb_mem != MAP_FAILED)
			munmap(d->fb_mem, d->fb_size);
		if (d->fb_fd >= 0)
			close(d->fb_fd);
	}
	if (d->sws) sws_freeContext(d->sws);
	if (d->tex) SDL_DestroyTexture(d->tex);
	if (d->ren) SDL_DestroyRenderer(d->ren);
	if (d->win) SDL_DestroyWindow(d->win);
	free(d->rgb);
	memset(d, 0, sizeof(*d));
}

/* Decode one packet, presenting every frame that comes out. */
static int decode_packet(AVCodecContext *dec, AVPacket *pkt, AVFrame *frame,
			 Display *d, long *frames, double *bytes)
{
	int ret = avcodec_send_packet(dec, pkt);
	if (ret < 0 && ret != AVERROR(EAGAIN))
		return ret;
	if (pkt)
		*bytes += pkt->size;

	while (ret >= 0) {
		ret = avcodec_receive_frame(dec, frame);
		if (ret == AVERROR(EAGAIN) || ret == AVERROR_EOF)
			break;
		if (ret < 0)
			return ret;
		display_resize(d, frame->width, frame->height);
		display_show(d, frame);
		(*frames)++;
	}
	return 0;
}

static void drain_events(Display *d)
{
	SDL_Event ev;
	if (d->is_fb)
		return;
	while (SDL_PollEvent(&ev)) {
		if (ev.type == SDL_QUIT)
			g_quit = 1;
		else if (ev.type == SDL_KEYDOWN &&
			 ev.key.keysym.sym == SDLK_ESCAPE)
			g_quit = 1;
		else if (ev.type == SDL_WINDOWEVENT &&
			 ev.window.event == SDL_WINDOWEVENT_CLOSE)
			g_quit = 1;
	}
	(void)d;
}

/* One connection lifetime: plays until EOF, error or quit request. */
static int play_session(const Options *o, Display *d)
{
	AVFormatContext *fmt = NULL;
	AVCodecContext *dec = NULL;
	AVPacket *pkt = NULL;
	AVFrame *frame = NULL;
	int vidx = -1, ret = 0;
	long frames = 0;
	double bytes = 0, t0 = now_seconds();

	if (open_stream(o, &fmt, &dec, &vidx) < 0)
		return -1;

	pkt = av_packet_alloc();
	frame = av_frame_alloc();

	for (;;) {
		if (g_quit)
			break;
		drain_events(d);
		if (g_quit)
			break;

		ret = av_read_frame(fmt, pkt);
		if (ret < 0) {
			if (ret != AVERROR_EOF && ret != AVERROR(EAGAIN))
				fprintf(stderr, "telaris-display-recv: stream ended (%s)\n",
					av_err2str(ret));
			else
				fprintf(stderr, "telaris-display-recv: stream ended\n");
			break;
		}
		if (pkt->stream_index != vidx) {
			av_packet_unref(pkt);
			continue;
		}
		ret = decode_packet(dec, pkt, frame, d, &frames, &bytes);
		av_packet_unref(pkt);
		if (ret < 0)
			break;
	}

	if (o->stats && frames > 0) {
		double dt = now_seconds() - t0;
		if (dt > 0)
			fprintf(stderr, "telaris-display-recv: %ld frames, %.1f fps, %.2f Mbps\n",
				frames, frames / dt, bytes * 8.0 / dt / 1e6);
	}

	av_frame_free(&frame);
	av_packet_free(&pkt);
	avcodec_free_context(&dec);
	avformat_close_input(&fmt);
	return 0;
}

int main(int argc, char **argv)
{
	Options o = { .port = 5000, .fullscreen = 1, .window_w = 1280,
		      .window_h = 720, .once = 0, .stats = 0 };
	Display d;
	char *end;
	int i, rc = 0;

	for (i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--host") && i + 1 < argc)
			o.host = argv[++i];
		else if (!strcmp(argv[i], "--port") && i + 1 < argc)
			o.port = (int)strtol(argv[++i], NULL, 10);
		else if (!strcmp(argv[i], "--fullscreen"))
			o.fullscreen = 1;
		else if (!strcmp(argv[i], "--no-fullscreen"))
			o.fullscreen = 0;
		else if (!strcmp(argv[i], "--window") && i + 1 < argc) {
			char *x = strchr(argv[++i], 'x');
			if (x) {
				o.window_w = (int)strtol(argv[i], &end, 10);
				o.window_h = (int)strtol(x + 1, NULL, 10);
			}
		} else if (!strcmp(argv[i], "--fbdev") && i + 1 < argc)
			o.fbdev = argv[++i];
		else if (!strcmp(argv[i], "--once"))
			o.once = 1;
		else if (!strcmp(argv[i], "--stats"))
			o.stats = 1;
		else if (!strcmp(argv[i], "-h") || !strcmp(argv[i], "--help")) {
			usage();
			return 0;
		} else {
			usage();
			return 2;
		}
	}
	if (!o.host) {
		usage();
		return 2;
	}

	if (o.port <= 0 || o.port > 65535) {
		fprintf(stderr, "telaris-display-recv: invalid port\n");
		return 2;
	}

	signal(SIGINT, on_signal);
	signal(SIGTERM, on_signal);
	signal(SIGPIPE, SIG_IGN);

	av_log_set_level(AV_LOG_ERROR);
	avformat_network_init();

	memset(&d, 0, sizeof(d));
	d.fb_fd = -1;
	if (o.fbdev) {
		if (display_init_fb(&d, o.fbdev) < 0)
			return 1;
	} else {
		if (SDL_Init(SDL_INIT_VIDEO) != 0) {
			fprintf(stderr, "telaris-display-recv: SDL init: %s\n", SDL_GetError());
			return 1;
		}
		if (display_init(&d, &o, o.window_w, o.window_h) < 0) {
			SDL_Quit();
			return 1;
		}
	}

	while (!g_quit) {
		if (play_session(&o, &d) < 0) {
			if (o.once) {
				rc = 1;
				break;
			}
			if (!g_quit) {
				fprintf(stderr, "telaris-display-recv: retrying in 1s\n");
				sleep(1);
			}
		} else if (o.once) {
			break;
		} else if (!g_quit) {
			sleep(1); /* reconnect after a clean stream end */
		}
	}

	display_destroy(&d);
	if (!o.fbdev)
		SDL_Quit();
	avformat_network_deinit();
	return rc;
}
