#include <libcamera/libcamera.h>

#include <cstdio>
#include <memory>
#include <string>

using namespace libcamera;

int main()
{
	auto cm = std::make_unique<CameraManager>();
	if (int ret = cm->start(); ret) {
		std::printf("CameraManager::start: %d\n", ret);
		return 1;
	}
	std::printf("cameras: %zu\n", cm->cameras().size());
	for (const auto &cam : cm->cameras()) {
		const auto &p = cam->properties();
		std::printf("  %s model=%s\n", cam->id().c_str(), std::string(p.get(properties::Model).value_or("?")).c_str());
		if (cam->acquire() == 0) {
			auto cfg = cam->generateConfiguration({ StreamRole::Viewfinder, StreamRole::Raw });
			if (cfg) {
				cfg->validate();
				for (const auto &sc : *cfg)
					std::printf("    %s\n", sc.toString().c_str());
			}
			cam->release();
		}
	}
	cm->stop();
	return 0;
}
