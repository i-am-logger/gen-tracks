// One render per process. Rust checks and supplies the three pinned model
// files. The private working directory keeps the prompt off the command line.
#include <stable-diffusion.h>
#define STB_IMAGE_WRITE_STATIC
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include <stb_image_write.h>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <memory>
#include <stdexcept>
#include <string>

namespace {
void check(sd_status_t status) {
    if (status != SD_STATUS_OK) {
        auto error = sd_get_last_error();
        throw std::runtime_error(error && *error ? error : "Artwork engine error");
    }
}

void progress(const sd_generation_progress_t *p, void *) {
    if (!p->stage || std::strcmp(p->stage, "sampling") != 0) return;
    if (p->completed == 0) std::fprintf(stderr, "sampling started:\n");
    std::fprintf(stderr, "| %lld/%lld\n", (long long)p->completed, (long long)p->total);
}

using Options = std::unique_ptr<sd_opt_t, decltype(&sd_opt_free)>;
}

int gt_cover_main(int argc, char **argv) {
    // --cover model device vram diffusion encoder decoder steps seed
    if (argc != 10) return 2;
    const bool flux = std::strcmp(argv[2], "flux") == 0;
    if (!flux && std::strcmp(argv[2], "qwen-image") != 0) return 2;
    std::ifstream input("prompt.txt", std::ios::binary);
    const std::string prompt{std::istreambuf_iterator<char>(input), {}};
    if (prompt.empty() || prompt.size() > 8000) return 2;

    sd_set_log_callback([](sd_log_level_t level, const char *text, void *) {
        if (level >= SD_LOG_WARN && text) std::fputs(text, stderr);
    }, nullptr, false);

    Options model(sd_ctx_opt_create(), sd_opt_free);
    Options image(sd_img_gen_opt_create(), sd_opt_free);
    if (!model || !image) throw std::bad_alloc();
    check(sd_opt_set_string(model.get(), "backend", argv[3]));
    if (std::strcmp(argv[3], "CPU") != 0) {
        check(sd_opt_set_string(model.get(), "params_backend", "*=cpu"));
        check(sd_opt_set_string(model.get(), "max_vram", argv[4]));
    }
    check(sd_opt_set_string(model.get(), "diffusion_model_path", argv[5]));
    check(sd_opt_set_string(model.get(), "llm_path", argv[6]));
    check(sd_opt_set_string(model.get(), "vae_path", argv[7]));
    check(sd_opt_set_int(model.get(), "n_threads", 8));
    check(sd_opt_set_string(model.get(), "attn_type", "flash"));
    check(sd_opt_set_bool(model.get(), "run_once", true));
    check(sd_opt_set_string(image.get(), "prompt", prompt.c_str()));
    check(sd_opt_set_int(image.get(), "width", 1024));
    check(sd_opt_set_int(image.get(), "height", 1024));
    check(sd_opt_set_int(image.get(), "sample.steps", std::stoi(argv[8])));
    check(sd_opt_set_int(image.get(), "seed", std::stoll(argv[9])));
    check(sd_opt_set_string(image.get(), "sample.method", "euler"));
    check(sd_opt_set_float(image.get(), "sample.guidance.txt_cfg", flux ? 1.0 : 2.5));
    if (!flux) check(sd_opt_set_float(image.get(), "sample.flow_shift", 3.0));
    check(sd_opt_set_bool(image.get(), "vae_tiling.enabled", true));
    check(sd_opt_set_int(image.get(), "vae_tiling.tile_size_w", 512));
    check(sd_opt_set_int(image.get(), "vae_tiling.tile_size_h", 512));
    check(sd_opt_set_float(image.get(), "vae_tiling.target_overlap", 0.25));

    sd_ctx_t *ctx = nullptr;
    check(sd_ctx_create(model.get(), &ctx));
    std::unique_ptr<sd_ctx_t, decltype(&sd_ctx_free)> context(ctx, sd_ctx_free);
    check(sd_ctx_set_progress_callback(ctx, progress, nullptr, nullptr));
    sd_result_t *output = nullptr;
    check(sd_generate_image(ctx, image.get(), &output));
    std::unique_ptr<sd_result_t, decltype(&sd_result_free)> result(output, sd_result_free);
    auto rgb = sd_result_get_image(output, 0);
    if (!rgb || sd_tensor_type(rgb) != SD_TENSOR_U8 || sd_tensor_rank(rgb) != 3 ||
        sd_tensor_dim(rgb, 0) != 3 || sd_tensor_dim(rgb, 1) != 1024 || sd_tensor_dim(rgb, 2) != 1024 ||
        sd_tensor_byte_size(rgb) != 1024 * 1024 * 3 || !sd_tensor_data(rgb))
        throw std::runtime_error("Expected a 1024 by 1024 RGB image.");
    if (!stbi_write_png("cover.png", 1024, 1024, 3, sd_tensor_data(rgb), 1024 * 3))
        throw std::runtime_error("Could not save the generated cover.");
    std::fprintf(stderr, "Gen Tracks saved cover.png successfully.\n");
    return 0;
}
