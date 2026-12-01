# Surimono's pinned SwaTex source

This local Swift package is built from the upstream revision in
`UPSTREAM.json`. It retains upstream's package, sources, tests, tools,
and notices. Upstream GitHub workflows, its Git ignore file and SPI
metadata are not used by Surimono and are not included. The source
tree is already patched, so Xcode and SwiftPM do not download or
modify SwaTex while building.

To refresh it, export the new reviewed upstream revision, omit the
same files, and apply the patches in order in a scratch directory outside
the Surimono working copy. Run
`git apply Patches/0001-fixed-inter-atom-spacing.patch` from this
scratch package's root, then copy the result into the repository (save the
patches outside the snapshot before replacing it). Update the provenance, preserve the upstream notices, run the
SwaTex and Surimono tests, and regenerate the catalog with
`make math-catalog`. Verify any changes to shipped notices and fonts.
Do not change unrelated dependencies during a refresh.

The patch adds only an opt-in layout option. TeX register parsing is
outside SwaTex and is confined to Surimono's LaTeX reader.
