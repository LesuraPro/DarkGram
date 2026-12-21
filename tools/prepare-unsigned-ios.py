"""Prepare the CI-only source copy for an unsigned IPA to be signed by SideStore."""
from pathlib import Path
import shutil


def prepare(root):
    # The pinned rules skip signing but still request a profile to embed on devices.
    # Only skip that packaging step for unsigned apps/extensions with no profile.
    source = root / 'build-system/bazel-rules/rules_apple'
    destination = source.with_name('rules_apple_unsigned')
    relative = Path('apple/internal/ios_rules.bzl')
    rules = (source / relative).read_text(encoding='utf-8')
    marker = ('    if platform_prerequisites.platform.is_device:\n'
              '        processor_partials.append(\n'
              '            partials.provisioning_profile_partial(\n')
    for rule in ('_ios_application_impl', '_ios_extension_impl'):
        start = rules.index('def ' + rule + '(ctx):')
        end = rules.index('\ndef ', start + 1)
        body = rules[start:end]
        if (body.count(marker) != 1 or 'features = features_support.compute_enabled_features(' not in body
                or 'provisioning_profile = ctx.file.provisioning_profile' not in body):
            raise RuntimeError('Review updated rules_apple for ' + rule)
        updated = body.replace(marker, marker.replace(
            'platform_prerequisites.platform.is_device:',
            'platform_prerequisites.platform.is_device and (provisioning_profile or "disable_legacy_signing" not in features):'
        ))
        rules = rules[:start] + updated + rules[end:]

    module = root / 'MODULE.bazel'
    config = module.read_text(encoding='utf-8')
    old = 'path = "./build-system/bazel-rules/rules_apple"'
    if config.count(old) != 1:
        raise RuntimeError('Expected the pinned rules_apple module override')
    shutil.copytree(source, destination, symlinks=True, ignore=shutil.ignore_patterns('.git'))
    (destination / relative).write_text(rules, encoding='utf-8')
    module.write_text(config.replace(old, old[:-1] + '_unsigned"'), encoding='utf-8')


if __name__ == '__main__':
    prepare(Path.cwd())
