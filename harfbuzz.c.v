module harfbuzz

$if macos {
	#flag -I@VMODROOT/include/harfbuzz
	#flag @VMODROOT/.vpm-binaries/libharfbuzz.a
	#flag -framework CoreFoundation
	#flag -framework CoreGraphics
	#flag -framework CoreText
	#flag -lc++
} $else $if linux {
	#flag -I@VMODROOT/include/harfbuzz
	#flag @VMODROOT/.vpm-binaries/libharfbuzz.a
	#flag -lstdc++
	#flag -lm
} $else {
	#pkgconfig harfbuzz
}

#include <hb.h>

fn C.hb_version_string() &char
fn C.hb_shape_list_shapers() &&char

// version returns the linked HarfBuzz version.
pub fn version() string {
	return unsafe { cstring_to_vstring(C.hb_version_string()) }
}

// shapers lists the shaping backends available in the linked library.
pub fn shapers() []string {
	list := C.hb_shape_list_shapers()
	mut result := []string{}
	for i := 0; unsafe { list[i] != nil }; i++ {
		result << unsafe { cstring_to_vstring(list[i]) }
	}
	return result
}
