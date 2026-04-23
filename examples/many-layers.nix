# Builds an image whose layer stack mirrors the foldImageLayers-style
# nesting pattern used by downstream wrappers: N layers where layer i
# takes layers 0..i-1 as its `layers` input. That shape produces
# `nestedLayers` lists whose cumulative size grows O(N^3) — buildLayer
# computes `nestedLayers = flatten(map(.nestedLayers) layers) ++
# layers`, so each L_i carries ~i(i+1)/2 entries and buildImage's
# concatMap across the whole chain is cubic in N. Those paths are
# then space-joined into a single positional argv on the
# `nix2container image …` exec, and past N≈10 the argv overflows
# ARG_MAX / MAX_ARG_STRLEN on standard Linux and bash fails with
# "Argument list too long" (E2BIG).
#
# With --layers-file, nix writes the expanded path list to a file and
# passes only that single path on argv; the chain builds cleanly.
#
# N kept deliberately modest — this pattern also holds whole
# derivation attrsets in the evaluator, so eval itself starts OOMing
# around N=20–30. N=12 is comfortably above the argv threshold and
# well below the eval-memory cliff.
{
  pkgs,
  nix2container,
}:
let
  N = 12;

  marker = i: pkgs.writeTextFile {
    name = "marker-${toString i}";
    destination = "/markers/layer-${toString i}";
    text = "marker ${toString i}\n";
  };

  chain = pkgs.lib.foldl'
    (
      acc: i:
      acc
      ++ [
        (nix2container.buildLayer {
          copyToRoot = marker i;
          layers = acc;
          reproducible = false;
        })
      ]
    )
    [ ]
    (pkgs.lib.range 0 (N - 1));
in
nix2container.buildImage {
  name = "many-layers";
  layers = chain;
  config = {
    entrypoint = [
      "${pkgs.coreutils}/bin/cat"
      "/markers/layer-${toString (N - 1)}"
    ];
  };
}
