# SPDX-License-Identifier: Apache-2.0
"""Record the objects and evidence of the same proved Bazel targets."""

load("//bazel:proofs.bzl", "ProofInfo")
load("//bazel:rules.bzl", "CrateInfo")

def _checked_impl(ctx):
    required = [ctx.file.compiler] + ctx.files.sources
    transitive = []
    for dep in ctx.attr.libraries:
        crate = dep[CrateInfo]
        proof = dep[ProofInfo]
        if proof.is_sliced and dep.label != Label("//library/core"):
            fail("Q35 needs a whole theorem for every firmware library")
        required.extend([crate.interface, crate.codegen_interface, proof.theorem, proof.contracts])
        transitive.extend([crate.objects, proof.theorems, proof.checks])
    files = depset(required, transitive = transitive)
    manifest = ctx.actions.declare_file(ctx.label.name + ".sha256")
    ctx.actions.run_shell(
        inputs = files,
        outputs = [manifest],
        arguments = [manifest.path, ctx.actions.args().add_all(files)],
        command = 'set -eu; dest=$1; shift; sha256sum "$@" > "$dest"',
        mnemonic = "Q35ProofManifest",
    )
    return [DefaultInfo(files = depset([manifest], transitive = [files]))]

checked = rule(
    implementation = _checked_impl,
    attrs = {
        "compiler": attr.label(default = "//:bootstrapped", allow_single_file = True),
        "libraries": attr.label_list(providers = [CrateInfo, ProofInfo]),
        "sources": attr.label_list(),
    },
)
