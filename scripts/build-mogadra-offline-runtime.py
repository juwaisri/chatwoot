#!/usr/bin/env python3
"""Package the tested 4.18 fork without dependency downloads or production mounts.

Inputs are a clean committed source checkout and the manifest emitted by the
offline Vite build. The admitted dependency image contains production gems only.
The build container gets source/assets read-only, synthetic build variables,
no network, and no database, Redis, storage, credentials, or evidence mount.
"""
import argparse
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import time

BASE = 'sha256:6560f9e5fb961c1ab5fb787d7a755eb7f9c9f23bbd563638cceb6b6d71c6e733'
parser = argparse.ArgumentParser()
parser.add_argument('--source', type=pathlib.Path, required=True)
parser.add_argument('--assets-manifest', type=pathlib.Path, required=True)
parser.add_argument('--output', type=pathlib.Path, required=True)
parser.add_argument('--image', required=True)
parser.add_argument('--container', required=True)
args = parser.parse_args()
source = args.source.resolve()
out = args.output.resolve()
assert not out.exists()
assert subprocess.check_output(['git', '-C', str(source), 'status', '--porcelain', '--untracked-files=no']).strip() == b''
revision = subprocess.check_output(['git', '-C', str(source), 'rev-parse', 'HEAD']).decode().strip()
tree = subprocess.check_output(['git', '-C', str(source), 'rev-parse', 'HEAD^{tree}']).decode().strip()
base = json.loads(subprocess.check_output(['docker', 'image', 'inspect', BASE]))[0]
assert base['Id'] == BASE
assert 'BUNDLE_WITHOUT=development:test' in base['Config']['Env']
out.mkdir(mode=0o700)
context = out / 'source'
context.mkdir(mode=0o700)
excluded = ('spec/', 'test/', 'tests/', '.github/', '.gitlab/', '.husky/', '.windsurf/', 'docs/', 'log/', 'tmp/')
files = subprocess.check_output(['git', '-C', str(source), 'ls-files', '-z']).decode().split('\0')[:-1]
manifest = {}

def copy_file(relative):
    src = source / relative
    dst = context / relative
    assert src.is_file() and not src.is_symlink(), relative
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)
    manifest[relative] = hashlib.sha256(dst.read_bytes()).hexdigest()

for file in files:
    if file.startswith(excluded) or file in ['CLAUDE.md', 'AGENTS.md']:
        continue
    assert file not in ['.env', 'config/master.key'] and not file.endswith(('.key', '.log')), file
    assert not file.endswith('.pem') or file == 'config/rds-ca-2019-root.pem', file
    copy_file(file)
assets = json.loads(args.assets_manifest.read_text())
for file, expected in assets.items():
    assert file.startswith(('public/vite/', 'public/packs/')) and '..' not in pathlib.PurePosixPath(file).parts
    assert hashlib.sha256((source / file).read_bytes()).hexdigest() == expected['sha256'], file
    copy_file(file)
(context / '.git_sha').write_text(revision + '\n')
manifest['.git_sha'] = hashlib.sha256((context / '.git_sha').read_bytes()).hexdigest()
(out / 'input-manifest.json').write_text(json.dumps(manifest, sort_keys=True, indent=2))
precompile = out / 'precompile.rb'
precompile.write_text('''ENV['VITE_RUBY_SKIP_ASSETS_PRECOMPILE_EXTENSION']='true'
require '/app/config/boot'
require 'rake'
Rake.application.init
load '/app/Rakefile'
# SDK and Vite outputs were built offline and are verified against their manifest.
# Suppress only the redundant pnpm install/build task; keep Sprockets compilation.
Rake::Task['before_assets_precompile'].clear
Rake::Task['assets:precompile'].invoke
''')
cmd = ['docker', 'run', '--name', args.container, '--network', 'none', '--cap-drop', 'ALL',
       '--security-opt', 'no-new-privileges', '--memory', '2g', '--memory-swap', '2g', '--cpus', '2', '--pids-limit', '256',
       '--tmpfs', '/tmp:rw,size=256m', '--tmpfs', '/app/tmp:rw,size=256m', '--tmpfs', '/app/log:rw,size=32m',
       '--mount', 'type=bind,src=' + str(context) + ',dst=/source,readonly',
       '--mount', 'type=bind,src=' + str(precompile) + ',dst=/precompile.rb,readonly',
       '--entrypoint', 'sh', BASE, '-c',
       'cp -af /source/. /app/ && bundle check && '
       'SECRET_KEY_BASE=synthetic_offline_asset_build_only '
       'POSTGRES_HOST=127.0.0.1 REDIS_URL=redis://127.0.0.1:9 '
       'RAILS_LOG_TO_STDOUT=true LOG_LEVEL=warn bundle exec ruby /precompile.rb']
started = time.monotonic()
with (out / 'build.log').open('xb') as log:
    try:
        result = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, timeout=900)
    except subprocess.TimeoutExpired:
        exact = json.loads(subprocess.check_output(['docker', 'inspect', args.container]))[0]
        assert exact['Name'] == '/' + args.container and exact['HostConfig']['NetworkMode'] == 'none'
        subprocess.run(['docker', 'stop', '--time', '10', exact['Id']], stdout=log, stderr=subprocess.STDOUT, check=True)
        raise
container = json.loads(subprocess.check_output(['docker', 'inspect', args.container]))[0]
record = {'base': BASE, 'source_commit': revision, 'source_tree': tree, 'exit': result.returncode,
          'container': container['Id'], 'state': container['State'], 'network': container['HostConfig']['NetworkMode'],
          'elapsed_seconds': round(time.monotonic() - started, 3),
          'inputs_sha256': hashlib.sha256((out / 'input-manifest.json').read_bytes()).hexdigest(),
          'assets_manifest_sha256': hashlib.sha256(args.assets_manifest.read_bytes()).hexdigest()}
(out / 'result.json').write_text(json.dumps(record, indent=2))
assert result.returncode == 0 and not container['State']['Running']
changes = [
    'ENTRYPOINT ["/usr/bin/env"]',
    'CMD ["bundle","exec","rails","server","-b","0.0.0.0","-p","3000"]',
    'EXPOSE 3000',
    'LABEL org.opencontainers.image.revision=' + revision,
    'LABEL com.mogadra.source-tree=' + tree,
    'LABEL com.mogadra.runtime-base=' + BASE,
    'LABEL com.mogadra.assets-sha256=' + record['assets_manifest_sha256'],
]
commit = ['docker', 'commit']
for change in changes:
    commit.extend(['--change', change])
record['image_id'] = subprocess.check_output([*commit, container['Id'], args.image], timeout=180).decode().strip()
record['image'] = args.image
(out / 'result.json').write_text(json.dumps(record, indent=2))
print(json.dumps(record), flush=True)
