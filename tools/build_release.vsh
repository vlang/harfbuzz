import crypto.sha256
import json2
import os

const version = '15.1.0'
const source_sha = '5c057929413b8664592fea67edea5c2c47b4ffb0bf5f4accb5164bc6acc69d94'
// The release tag adds a package revision to the HarfBuzz version: revision 2 added the
// FreeType integration and the Linux archives.
const release = 'v15.1.0-2'

// FreeType's headers compile hb-ft.cc, HarfBuzz's FreeType integration. The archives do not
// contain FreeType: an application that calls hb_ft_* links its own FreeType.
const freetype_version = '2.13.2'
const freetype_url = 'https://gitlab.freedesktop.org/freetype/freetype/-/archive/VER-2-13-2/freetype-VER-2-13-2.tar.gz'
const freetype_sha = '427201f5d5151670d05c1f5b45bef5dda1f2e7dd971ef54f0feaaa7ffd2ab90c'

fn checked(args []string) !string {
	result := os.exec(args)
	if result.exit_code != 0 { return error(result.output) }
	return result.output.trim_space()
}

fn fetch(url string, path string, sha string) ! {
	if !os.is_file(path) {
		checked(['curl', '--fail', '--location', '--retry', '3', '--output', path, url])!
	}
	if sha256.sum(os.read_bytes(path)!).hex() != sha { return error('SHA256 mismatch for ${url}') }
}

// Builds the release archives of the host: both macOS architectures on macOS, the host's
// architecture on Linux. The targets of the other hosts in vpm-binaries.json are kept.
fn main() {
	host := os.user_os()
	if host !in ['macos', 'linux'] { panic('macOS or Linux is required') }
	root := os.dir(os.dir(@FILE))
	dist := os.join_path(root, 'dist')
	os.mkdir_all(dist)!
	work := os.join_path(dist, 'sources')
	os.mkdir_all(work)!
	archive := os.join_path(dist, 'harfbuzz-${version}-source.tar.gz')
	fetch('https://codeload.github.com/harfbuzz/harfbuzz/tar.gz/refs/tags/${version}', archive,
		source_sha)!
	// The checksum pins this exact upstream archive. Do not extract its
	// contributor-guidance symlink, which is unrelated to the library build.
	checked(['tar', '-xzf', archive, '-C', work, '--exclude=harfbuzz-${version}/CLAUDE.md'])!
	freetype_archive := os.join_path(dist, 'freetype-${freetype_version}.tar.gz')
	fetch(freetype_url, freetype_archive, freetype_sha)!
	checked(['tar', '-xzf', freetype_archive, '-C', work])!
	freetype_include := os.join_path(work, 'freetype-VER-2-13-2', 'include')
	source := os.join_path(work, 'harfbuzz-${version}', 'src')
	mut features := []string{}
	for line in os.read_file(os.join_path(source, 'hb-features.h.in'))!.split_into_lines() {
		if line.starts_with('#mesondefine ') {
			name := line.all_after('#mesondefine ')
			// The headers serve every target: CoreText exists in the macOS archives only.
			features << if name == 'HB_HAS_FREETYPE' {
				'#define ${name} 1'
			} else if name == 'HB_HAS_CORETEXT' {
				'#ifdef __APPLE__\n#define ${name} 1\n#endif'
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
	mut options := ['-std=c++11', '-O3', '-DNDEBUG', '-fPIC', '-DHAVE_PTHREAD=1', '-DHAVE_ATEXIT=1',
		'-DHAVE_MPROTECT=1', '-DHAVE_SYSCONF=1', '-DHAVE_GETPAGESIZE=1', '-DHAVE_MMAP=1',
		'-DHAVE_ISATTY=1', '-DHAVE_UNISTD_H=1', '-DHAVE_SYS_MMAN_H=1', '-DHAVE_STDBOOL_H=1']
	mut sdk := ''
	mut builds := map[string][]string{}
	if host == 'macos' {
		sdk = checked(['xcrun', '--sdk', 'macosx', '--show-sdk-path'])!
		options << ['-DHAVE_CORETEXT=1', '-mmacosx-version-min=11.0', '-isysroot', sdk]
		builds['macos-arm64'] = ['-arch', 'arm64']
		builds['macos-amd64'] = ['-arch', 'x86_64']
	} else {
		arch := checked(['uname', '-m'])!
		target := match arch {
			'x86_64' { 'linux-amd64' }
			'aarch64', 'arm64' { 'linux-arm64' }
			else { panic('unsupported Linux architecture ${arch}') }
		}
		builds[target] = []string{}
	}
	// The FreeType integration is its own object: the linker takes it only into
	// applications that call hb_ft_*, so others need no FreeType.
	freetype_options := ['-DHAVE_FREETYPE=1', '-DHAVE_FT_GET_VAR_BLEND_COORDINATES=1',
		'-DHAVE_FT_SET_VAR_BLEND_COORDINATES=1', '-DHAVE_FT_DONE_MM_VAR=1',
		'-DHAVE_FT_GET_TRANSFORM=1', '-I' + freetype_include]
	manifest := os.join_path(root, 'vpm-binaries.json')
	mut targets := map[string][]map[string]string{}
	if text := os.read_file(manifest) {
		previous := json2.decode[map[string]json2.Any](text) or { map[string]json2.Any{} }
		if all := previous['targets'] {
			for name, entries in all.as_map() {
				if name in builds { continue }
				mut kept := []map[string]string{}
				for entry in entries.as_array() {
					mut fields := map[string]string{}
					for key, value in entry.as_map() { fields[key] = value.str() }
					kept << fields
				}
				targets[name] = kept
			}
		}
	}
	for target, target_options in builds {
		core := os.join_path(dist, '${target}-harfbuzz.o')
		ft := os.join_path(dist, '${target}-hb-ft.o')
		asset := 'harfbuzz-${version}-${target}.a'
		output := os.join_path(dist, asset)
		core_command := ['clang++', ...options, ...target_options, '-c',
			os.join_path(source, 'harfbuzz.cc'), '-o', core]
		ft_command := ['clang++', ...options, ...target_options, ...freetype_options, '-c',
			os.join_path(source, 'hb-ft.cc'), '-o', ft]
		println('Building ${target} with -O3 -DNDEBUG, without Graphite2, with hb-ft as its own object')
		checked(core_command)!
		checked(ft_command)!
		os.rm(output) or {}
		// Deterministic archives, without member times: Apple's ar reads ZERO_AR_DATE, GNU ar D.
		checked(if host == 'macos' {
			['env', 'ZERO_AR_DATE=1', 'ar', 'rcs', output, core, ft]
		} else {
			['ar', 'rcsD', output, core, ft]
		})!
		symbols := checked(['nm', '-u', core])!
		if symbols.split_into_lines().any(it.contains('gr_') || it.contains(' FT_') || it.contains('_FT_')) {
			panic('the HarfBuzz object references Graphite2 or FreeType')
		}
		sha := sha256.sum(os.read_bytes(output)!).hex()
		targets[target] = [{
			'path':   'libharfbuzz.a'
			'url':    'https://github.com/vlang/harfbuzz/releases/download/${release}/${asset}'
			'sha256': sha
		}]
		os.write_file(os.join_path(dist, '${target}-build.json'), json2.encode({
			'version':          version
			'source_sha256':    source_sha
			'freetype_sha256':  freetype_sha
			'target':           target
			'compiler':         checked(['clang++', '--version'])!
			'sdk':              if sdk == '' { '' } else { checked(['xcrun', '--show-sdk-version'])! }
			'compile_commands': core_command.join(' ') + '\n' + ft_command.join(' ')
			'archive_sha256':   sha
			'optimization':     '-O3 -DNDEBUG'
		}))!
		os.rm(core)!
		os.rm(ft)!
	}
	os.write_file(manifest, '{"version":1,"targets":' + json2.encode(targets) + '}\n')!
	mut checksums := []string{}
	for name, entries in targets {
		for entry in entries {
			checksums << '${entry['sha256']}  ${entry['url'].all_after_last('/')}'
		}
		_ = name
	}
	os.write_file(os.join_path(dist, 'SHA256SUMS'), checksums.join('\n') + '\n')!
}
