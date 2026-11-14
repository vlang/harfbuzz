import crypto.sha256
import json2
import os

const version = '15.1.0'
const source_sha = '5c057929413b8664592fea67edea5c2c47b4ffb0bf5f4accb5164bc6acc69d94'

fn checked(args []string) !string {
	result := os.exec(args)
	if result.exit_code != 0 { return error(result.output) }
	return result.output.trim_space()
}

fn main() {
	if os.user_os() != 'macos' { panic('macOS and the Apple command-line tools are required') }
	root := os.dir(os.dir(@FILE))
	dist := os.join_path(root, 'dist')
	os.mkdir_all(dist)!
	work := os.join_path(dist, 'sources')
	os.mkdir_all(work)!
	archive := os.join_path(dist, 'harfbuzz-${version}-source.tar.gz')
	if !os.is_file(archive) {
		checked(['curl', '--fail', '--location', '--output', archive,
			'https://codeload.github.com/harfbuzz/harfbuzz/tar.gz/refs/tags/${version}'])!
	}
	if sha256.sum(os.read_bytes(archive)!).hex() != source_sha { panic('source SHA256 mismatch') }
	// The checksum pins this exact upstream archive. Do not extract its
	// contributor-guidance symlink, which is unrelated to the library build.
	checked(['tar', '-xzf', archive, '-C', work, '--exclude=harfbuzz-${version}/CLAUDE.md'])!
	source := os.join_path(work, 'harfbuzz-${version}', 'src')
	mut features := []string{}
	for line in os.read_file(os.join_path(source, 'hb-features.h.in'))!.split_into_lines() {
		if line.starts_with('#mesondefine ') {
			name := line.all_after('#mesondefine ')
			features << if name == 'HB_HAS_CORETEXT' {
				'#define ${name} 1'
			} else {
				'/* #undef ${name} */'
			}
		} else {
			features << line
		}
	}
	os.write_file(os.join_path(source, 'hb-features.h'), features.join('\n') + '\n')!
	include := os.join_path(root, 'include', 'harfbuzz')
	os.mkdir_all(include)!
	for name in os.ls(source)!.filter(it.ends_with('.h')) {
		os.cp(os.join_path(source, name), os.join_path(include, name))!
	}
	os.cp(os.join_path(work, 'harfbuzz-${version}', 'COPYING'), os.join_path(root, 'LICENSE.harfbuzz'))!
	sdk := checked(['xcrun', '--sdk', 'macosx', '--show-sdk-path'])!
	options := ['-std=c++11', '-O3', '-DNDEBUG', '-fPIC', '-DHAVE_CORETEXT=1', '-DHAVE_PTHREAD=1',
		'-DHAVE_ATEXIT=1', '-DHAVE_MPROTECT=1', '-DHAVE_SYSCONF=1', '-DHAVE_GETPAGESIZE=1',
		'-DHAVE_MMAP=1', '-DHAVE_ISATTY=1', '-DHAVE_UNISTD_H=1', '-DHAVE_SYS_MMAN_H=1',
		'-DHAVE_STDBOOL_H=1', '-mmacosx-version-min=11.0', '-isysroot', sdk]
	mut targets := map[string][]map[string]string{}
	mut checksums := []string{}
	for target, arch in {
		'macos-arm64': 'arm64'
		'macos-amd64': 'x86_64'
	} {
		object := os.join_path(dist, '${target}.o')
		asset := 'harfbuzz-${version}-${target}.a'
		output := os.join_path(dist, asset)
		command := ['clang++', ...options, '-arch', arch, '-c', os.join_path(source, 'harfbuzz.cc'),
			'-o', object]
		println('Building ${target} with -O3 -DNDEBUG, without Graphite2')
		checked(command)!
		os.rm(output) or {}
		checked(['ar', 'rcs', output, object])!
		symbols := checked(['nm', '-u', output])!
		if symbols.split_into_lines().any(it.trim_space().starts_with('_gr_') || it.trim_space().starts_with('U _gr_')) {
			panic('unexpected Graphite2 symbol')
		}
		sha := sha256.sum(os.read_bytes(output)!).hex()
		checksums << '${sha}  ${asset}'
		targets[target] = [{
			'path':   'libharfbuzz.a'
			'url':    'https://github.com/vlang/harfbuzz/releases/download/v${version}/${asset}'
			'sha256': sha
		}]
		os.write_file(os.join_path(dist, '${target}-build.json'), json2.encode({
			'version':         version
			'source_sha256':   source_sha
			'target':          target
			'compiler':        checked(['clang++', '--version'])!
			'sdk':             checked(['xcrun', '--show-sdk-version'])!
			'compile_command': command.join(' ')
			'archive_sha256':  sha
			'optimization':    '-O3 -DNDEBUG'
		}))!
		os.rm(object)!
	}
	os.write_file(os.join_path(root, 'vpm-binaries.json'), '{"version":1,"targets":' + json2.encode(targets) + '}\n')!
	os.write_file(os.join_path(dist, 'SHA256SUMS'), checksums.join('\n') + '\n')!
}
