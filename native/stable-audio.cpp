// A single generation or section edit. The parent supplies five verified GGUF paths
// and owns the private working directory, audio encoding and final publication.
#include <ggml-backend.h>
// The registered backends are statically linked. Never load plugins from
// the models directory or from the working directory of a render.
#define ggml_backend_load_all() ((void)0)
// The pinned ggml revision unified the accumulator precision setters.
#define ggml_flash_attn_ext_set_prec ggml_prec_set_acc
#include "sa3_pipeline.h"
#undef ggml_flash_attn_ext_set_prec
#undef ggml_backend_load_all
#include <array>
#include <cmath>
#include <fstream>
#include <iterator>

static void load_section(sa3::GenParams &p, const char *path, double start, double end) {
    // The Rust editor bounds the clip to the selection plus context on either
    // side. Only the selection will be spliced into the original recording.
    if (!(0 <= start && start < end && end <= p.target_n_samp / 44100.0 + 0.0001))
        throw std::runtime_error("Invalid Stable Audio section");
    p.init_n_samp = p.target_n_samp;
    p.init_n_ch = 2;
    p.init_sample_rate = 44100;
    p.init_audio.resize(size_t(p.init_n_samp) * 2);
    std::ifstream input(path, std::ios::binary);
    std::array<float, 8192> samples;
    for (int offset = 0; offset < p.init_n_samp; offset += 4096) {
        const int n = std::min(4096, p.init_n_samp - offset);
        if (!input.read(reinterpret_cast<char *>(samples.data()), n * 2 * sizeof(float)))
            throw std::runtime_error("Incomplete Stable Audio context");
        for (int i = 0; i < n; ++i) {
            p.init_audio[offset + i] = samples[i * 2];
            p.init_audio[p.init_n_samp + offset + i] = samples[i * 2 + 1];
        }
    }
    // Regenerate a short lead-in so the mask starts before the zero-padded
    // part of a continuation. Rust still owns the exact 40 ms crossfade.
    p.inpaint_start = std::max(0.0f, float(start) - p.splice.mask_overlap);
    if (std::abs(end - p.target_n_samp / 44100.0) < 0.0001) {
        // Mask through the last latent frame, including hidden release time.
        // An unmasked tail of zeroes can make the model stop several bars early.
        p.inpaint_end = -1.0f;
        p.fixed_prefix = p.inpaint_start > 0;
        p.inpaint_padding_sec = 4.0f;
    } else {
        p.inpaint_end = float(end);
    }
    p.splice.enabled = false;
}

int gt_sa3_main(int argc, char **argv) {
    // --sa3 device seconds seed steps tokenizer encoder conditioner DiT SAME [context start end]
    if (argc != 11 && argc != 14) return 2;
    const std::string device = argv[2];
    const double seconds = std::stod(argv[3]);
    sa3::GenParams p;
    p.seed = std::stoull(argv[4]);
    p.steps = std::stoi(argv[5]);
    if (!(seconds >= 1 && seconds <= 300) || p.steps < 1 || p.steps > 100) return 2;
    std::ifstream prompt("prompt.txt", std::ios::binary);
    p.prompt.assign(std::istreambuf_iterator<char>(prompt), {});
    if (p.prompt.empty() || p.prompt.size() > 8192) return 2;
    p.target_n_samp = int(std::lround(seconds * 44100));
    if (argc == 14) load_section(p, argv[11], std::stod(argv[12]), std::stod(argv[13]));
    // The small decoder needs a whole number of pairs of 4096-sample frames.
    p.frames = (p.target_n_samp + 8191) / 8192 * 2;
    p.keep_models = false;
    // Bound encoder memory when replacing a long section with context on both sides.
    p.encode_chunk_size = 512;
    p.decode_chunk_size = 512;
    p.loudness.peak_normalize_enabled = false;
    p.loudness.limiter_enabled = false;
    p.on_progress = [](const sa3::Progress &progress) {
        std::fprintf(stderr, "[sa3] progress %s %d\n", progress.stage,
                     int(progress.fraction * 1000));
    };
    sa3::ModelPaths paths{argv[6], argv[7], argv[8], argv[9], argv[10]};
    sa3::Pipeline pipe;
    const auto backend = device == "CPU" ? "cpu" : "gpu:" + device;
    pipe.load(paths, 0, backend.c_str());
    const auto audio = pipe.generate(p);
    if (audio.n_ch != 2 || audio.sample_rate != 44100 || audio.n_samp != p.target_n_samp ||
        audio.samples.size() != size_t(2 * audio.n_samp)) {
        throw std::runtime_error("Stable Audio returned incomplete stereo audio");
    }
    // Keep the raw float samples through true-peak metering and 24-bit FLAC
    // conversion. The upstream CLI's WAV writer quantizes to 16 bits.
    std::ofstream out;
    out.exceptions(std::ios::failbit | std::ios::badbit);
    out.open("take.f32", std::ios::binary);
    std::array<float, 8192> interleaved;
    for (int offset = 0; offset < audio.n_samp; offset += 4096) {
        const int n = std::min(4096, audio.n_samp - offset);
        for (int i = 0; i < n; ++i) {
            interleaved[i*2] = audio.samples[offset+i];
            interleaved[i*2+1] = audio.samples[audio.n_samp+offset+i];
        }
        out.write(reinterpret_cast<const char *>(interleaved.data()), n * 2 * sizeof(float));
    }
    out.close();
    return 0;
}
