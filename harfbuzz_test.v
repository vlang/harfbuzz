module harfbuzz

fn test_version_and_shaping_backends() {
	assert version() != ''
	assert 'ot' in shapers()
	$if macos {
		assert version() == '15.1.0'
		assert 'coretext' in shapers()
		assert 'graphite2' !in shapers()
	}
}
