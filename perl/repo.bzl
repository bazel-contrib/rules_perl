"""Rules for downloading hermetic Perl binaries"""

def _find_file(root, name, max_depth):
    """Breadth-first search for a file called `name` under `root`."""
    frontier = [root]
    for _ in range(max_depth):
        deeper = []
        for directory in frontier:
            for entry in directory.readdir():
                if entry.basename == name:
                    return entry
                if entry.is_dir:
                    deeper.append(entry)
        frontier = deeper
    return None

def _config_value(config_sh, key):
    """The value of `key='...'` in Config_heavy.pl's embedded config.sh, or "" if absent."""
    marker = "\n{}='".format(key)
    start = config_sh.find(marker)
    if start < 0:
        return ""
    start += len(marker)
    return config_sh[start:config_sh.index("'", start)]

def _config_flags(config_sh, key):
    """A whitespace-separated %Config value as a list of flags."""
    return [flag for flag in _config_value(config_sh, key).split(" ") if flag]

def _perl_download_impl(ctx):
    if not ctx.attr.integrity and not ctx.attr.sha256:
        fail("perl_download '{}': one of 'integrity' or 'sha256' is required".format(ctx.name))
    if ctx.attr.integrity and ctx.attr.sha256:
        fail("perl_download '{}': set 'integrity' or 'sha256', not both".format(ctx.name))

    ctx.report_progress("Downloading perl")

    ctx.download_and_extract(
        ctx.attr.urls,
        integrity = ctx.attr.integrity,
        sha256 = ctx.attr.sha256,
        stripPrefix = ctx.attr.strip_prefix,
    )

    # The flags XS modules must be compiled with live in %Config, not in
    # config.h (see PerlRuntimeInfo.ccflags); MakeMaker applies them to every
    # XS compile, so must perl_xs. Config_heavy.pl is plain text, so this needs
    # no perl to run -- the archive may be for another platform.
    #
    # Every perl since 5.8.1 ships Config_heavy.pl, but a trimmed-down
    # distribution may have dropped it. Such a perl cannot build XS by any
    # means (MakeMaker reads the same file) but still runs pure-Perl targets,
    # so a missing file only makes supports_xs false; perl_xs reports that.
    ctx.report_progress("Reading %Config")
    config_heavy = _find_file(ctx.path("."), "Config_heavy.pl", max_depth = 6)
    config_sh = ctx.read(config_heavy) if config_heavy else ""

    # Only a perl whose symbols live in a shared library has an import
    # library for XS objects to link against (Strawberry Perl's
    # libperl540.a, for perl540.dll). The libperl.a of a static build is the
    # whole interpreter, which a loadable object must not carry a second
    # copy of, so it is not offered.
    libperl = ""
    if _config_value(config_sh, "useshrplib") == "true":
        libperl = _config_value(config_sh, "libperl")

    ctx.report_progress("Creating Perl toolchain files")
    ctx.template(
        "BUILD.bazel",
        ctx.attr._build_tpl,
        substitutions = {
            "{cccdlflags}": repr(_config_flags(config_sh, "cccdlflags")),
            "{ccflags}": repr(_config_flags(config_sh, "ccflags")),
            # The compiler those flags are for: perl_xs needs to know when the
            # resolved C toolchain speaks a different dialect.
            "{cc}": repr(_config_value(config_sh, "cc")),
            # The extension DynaLoader looks for: so, bundle, or Strawberry
            # Perl's xs.dll.
            "{dlext}": repr(_config_value(config_sh, "dlext")),
            "{libperl}": repr(libperl),
            # A perl without dynamic loading (the fully static builds) cannot
            # load XS built after it.
            "{supports_xs}": repr(_config_value(config_sh, "usedl") == "define"),
        },
    )

    # Everything above comes from the attributes and the hash-checked archive,
    # so Bazel 8.3+ may keep the repository in its repo contents cache.
    if hasattr(ctx, "repo_metadata"):
        return ctx.repo_metadata(reproducible = True)
    return None

perl_download = repository_rule(
    implementation = _perl_download_impl,
    attrs = {
        "integrity": attr.string(
            doc = "Expected checksum of the downloaded archive in Subresource Integrity format, e.g. `sha256-<base64>`. Preferred over `sha256`.",
        ),
        "sha256": attr.string(
            doc = "Expected SHA-256 sum of the downloaded archive, hex encoded. Deprecated; use `integrity`.",
        ),
        # TODO - This only works for perl from a download
        # perl built in a tree or system perl would hate this
        "strip_prefix": attr.string(
            mandatory = True,
            doc = "Prefix to strip from perl distr tarballs",
        ),
        "urls": attr.string_list(
            mandatory = True,
            doc = "List of mirror URLs where a Perl distribution archive can be downloaded",
        ),
        "_build_tpl": attr.label(
            default = Label("@rules_perl//perl/private:BUILD.dist.bazel.tpl"),
        ),
    },
    doc = "Downloads a standard Perl distribution and installs a build file",
)
