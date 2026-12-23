package game

import "core:sys/windows"

// Settings > Accessibility > Visual effects > Animation effects
platform_calm :: proc() -> bool {
	SPI_GETCLIENTAREAANIMATION :: 0x1042
	animated: windows.BOOL = true
	windows.SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animated, 0)
	return !animated
}
