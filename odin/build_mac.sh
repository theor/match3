#!/bin/sh
# Builds the Mac version of the game: the sokol parts it imports, then the game itself.
# build.mjs only builds sokol for Windows. This does the same work for a Mac, with the
# Metal backend, and only for the parts the game imports, not all of them.
# Needs Odin, in $ODIN or ~/odin/dist/odin, and the Xcode command line tools.

set -e
cd "$(dirname "$0")"

if [ ! -d sokol-odin/sokol ]; then
	echo "The sokol bindings are missing. Run 'npm run build' once first; it downloads them." >&2
	exit 1
fi
if [ ! -d clay ]; then
	echo "The clay bindings are missing. Run 'npm run build' once first; it downloads them." >&2
	exit 1
fi

odin=${ODIN:-$HOME/odin/dist/odin}
if [ ! -x "$odin" ]; then
	echo "Odin was not found. Looked in: \$ODIN, $HOME/odin/dist/odin" >&2
	exit 1
fi

# The library names use x64, where uname says x86_64.
machine=$(uname -m)
case $machine in
	arm64) libarch=arm64 ;;
	x86_64) libarch=x64 ;;
	*) echo "Only arm64 and x64 Macs are set up here, not $machine." >&2; exit 1 ;;
esac

cd sokol-odin/sokol
for part in log app gfx glue; do
	lib=$part/sokol_${part}_macos_${libarch}_metal_release.a
	if [ -f "$lib" ]; then continue; fi
	echo "$lib"
	MACOSX_DEPLOYMENT_TARGET=10.13 clang -c -O2 -x objective-c -arch "$machine" -DNDEBUG -DIMPL -DSOKOL_METAL c/sokol_$part.c
	ar rcs "$lib" sokol_$part.o
	rm sokol_$part.o
done
cd ../..

mkdir -p out
"$odin" build . -vet -strict-style -o:speed -out:out/animal-blast
echo "out/animal-blast is built. Play it with: ./out/animal-blast"