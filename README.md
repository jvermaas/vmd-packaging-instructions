# Packaging VMD 2 for Ubuntu 26.04: A step by step guide

This guide takes someone who would like to compile VMD 2 themselves, and shows them how to build it into Debian packages for Ubuntu 26.04 (resolute) desktops.
The result is three packages:

- `vmd2-cuda`: VMD with CUDA and OptiX (GPU-accelerated QuickSurf and the like, plus the OptiX ray tracing renderers). It also starts on machines without an NVIDIA GPU; there it reports no CUDA devices.
- `vmd2`: the same VMD without CUDA. It conflicts with `vmd2-cuda`, so install one or the other.
- `vmd2-plugins`: the molfile readers and Tcl/Python plugins.

Both VMD packages include Python 3.14 support, the importable `vmd` Python module, and a Jupyter kernel ("VMD 2 (Python 3)").

The original version of this guide, for VMD 1.9.4 on older Ubuntu releases, was modelled off of the excellent [guide by Robin Betz](https://robinbetz.com/blog/2015/01/08/compiling-vmd-with-python-support/).
It is still in the history of this repository, at the last commit before the switch to VMD 2.

1. [Get access to the VMD source](#get-access-to-the-vmd-source)
2. [Install the build prerequisites](#install-the-build-prerequisites)
3. [Set up the packaging directory](#set-up-the-packaging-directory)
4. [Build the packages](#build-the-packages)
5. [Sign the packages](#sign-the-packages)
6. [Add the packages to a repository](#add-the-packages-to-a-repository)

## Get access to the VMD source

VMD 2 is developed in two GitLab repositories: [tcbgUIUC/vmd](https://gitlab.com/tcbgUIUC/vmd) and [tcbgUIUC/vmd-plugins](https://gitlab.com/tcbgUIUC/vmd-plugins).
Cloning them needs access, which is not meant to be hard to get: the developers at UIUC keep track of who downloads the source so they can report it for their NIH funding.
Make a GitLab account if you do not have one, open each project page, and use "Request access".
Once you have access, you can clone over HTTPS (with a [personal access token](https://docs.gitlab.com/user/profile/personal_access_tokens/) as the password) or over SSH with a key added to your GitLab account.

This guide builds the `rc/2.0.1-rc3` branch of both repositories, the 2.0.1 release candidate that the patches in [`patches/`](patches/) were made against.

## Install the build prerequisites

### Packages from the vmd-things PPA

A few programs and libraries VMD uses are not in Ubuntu, and are available from [my PPA](https://launchpad.net/~josh-vermaas/+archive/ubuntu/vmd-things).

```bash
#Add the repository
sudo add-apt-repository ppa:josh-vermaas/vmd-things
sudo apt-get update
#Install the packages
sudo apt install vmd-surf msms stride libactc actc-dev
```

`actc-dev` (with `libactc`) is needed to build VMD. `vmd-surf`, `msms` and `stride` are programs VMD runs: SURF and MSMS for molecular surfaces, and STRIDE for secondary structure.

The SURF 1.0 program from 1994 is packaged as `vmd-surf`, because there is an unrelated web browser package called `surf` that installs the same `/usr/bin/surf` path. `vmd-surf` declares a conflict with it, so apt will never pick the browser by mistake. The binary is still installed as `/usr/bin/surf`, which is where VMD expects to find it.

### Ubuntu packages

The build dependencies are listed in [`debian/control`](debian/control). Once the packaging directory is set up ([below](#set-up-the-packaging-directory)), the simplest way to install all of them is, from that directory:

```bash
sudo apt install devscripts debhelper equivs
sudo mk-build-deps -i -r debian/control
```

`mk-build-deps` makes a placeholder package that depends on everything in `Build-Depends`, installs it (which pulls the dependencies in), and removes the placeholder again. The dependencies themselves stay installed.

### CUDA

`vmd2-cuda` is built with Ubuntu's own CUDA toolkit, `nvidia-cuda-toolkit` (CUDA 12.4 on 26.04), which `mk-build-deps` installs along with the other build dependencies.
Using the distribution's toolkit keeps these instructions portable between Ubuntu releases: each release ships a toolkit that works with its own compilers and C library.

Whatever toolkit you use, use one toolkit for everything: `nvcc`, the CUDA headers, and the static CUDA runtime.
Mixing toolkits (for example Ubuntu's `nvcc` with headers from an NVIDIA toolkit in `/usr/local/cuda`) produces a VMD that reports "Detected a mismatch between CUDA runtime and GPU driver" and finds no GPUs.
The `Makefile` sets this up:

- `VMD_CUDA_DIR=/usr`: `nvcc`, the headers and `libcudart_static` all come from Ubuntu's packages.
- `VMD_NVCC_CCBIN=/usr/lib/nvidia-cuda-toolkit/bin/g++`: `nvcc` compiles host code with Ubuntu's wrapper, which runs a GCC version the toolkit supports. Ubuntu's default GCC is usually newer than CUDA accepts. The rest of VMD builds with the default compiler.

To build with a toolkit from NVIDIA instead, point both at it, for example `VMD_CUDA_DIR=/usr/local/cuda-12.6` and `VMD_NVCC_CCBIN=/usr/bin/g++-13`, and remove `nvidia-cuda-toolkit` and `nvidia-cuda-dev` from `Build-Depends`.

### OptiX 8.1

The OptiX renderers (`OptiXInternal`, `OptiXInteractive` and the interactive RTX display mode) are compiled against the OptiX 8.1 SDK headers.
Since OptiX 7, the SDK is headers only: the OptiX runtime ships with the NVIDIA driver, so there is no library to package.
Download the OptiX 8.1.0 SDK for Linux from [NVIDIA's developer site](https://developer.nvidia.com/designworks/optix/download) (under "All older versions"; it requires a free account), and package the headers with [fpm](https://github.com/jordansissel/fpm):

```bash
sudo apt install ruby
sudo gem install fpm
sh NVIDIA-OptiX-SDK-8.1.0-linux64-x86_64-*.sh --skip-license --include-subdir
cd NVIDIA-OptiX-SDK-8.1.0-linux64-x86_64
fpm -s dir -t deb -v 8.1.0 --iteration 1 --prefix=/usr -n liboptix-dev include/*
sudo dpkg -i liboptix-dev_8.1.0-1_amd64.deb
```

This puts `optix.h` and friends in `/usr/include`, where the `Makefile` points VMD (`VMD_OPTIX_DIR=/usr`).
NVIDIA's license does not allow redistributing the SDK, so keep this package to your own machines.

## Set up the packaging directory

The packaging directory is a checkout of this repository, with the two VMD repositories cloned inside it as `vmd` and `plugins`:

```
vmd2-packaging
|   Makefile        builds the plugins, vmd2, vmd2-cuda and the Python module
|   vmd.png
|
└───debian          control, rules, changelog, ...
└───patches         Debian changes to the VMD and plugin sources
└───vmd             clone of tcbgUIUC/vmd
└───plugins         clone of tcbgUIUC/vmd-plugins
```

```bash
git clone https://github.com/jvermaas/vmd-packaging-instructions.git vmd2-packaging
cd vmd2-packaging
git clone --branch rc/2.0.1-rc3 https://gitlab.com/tcbgUIUC/vmd.git vmd
git clone --branch rc/2.0.1-rc3 https://gitlab.com/tcbgUIUC/vmd-plugins.git plugins
for p in patches/*.patch; do patch -p1 < $p; done
```

The patches change only what a Debian build needs:

- [`01-plugins-gcc-fixes.patch`](patches/01-plugins-gcc-fixes.patch): lets STAMP, ClustalW and RNAView compile with current GCC, and builds cionize with CUDA.
- [`02-vmd-source-fixes.patch`](patches/02-vmd-source-fixes.patch): points `vmd.sh` at `/usr/bin/stride`, `/usr/bin/surf` and `/usr/bin/tachyon`; offscreen (EGL) rendering in the Python module, so `render snapshot` works in a Jupyter kernel; a bound on transparent surface recursion in the OptiX renderer; and `trans.get_center`/`set_center` in Python matching Tcl's `molinfo get/set center`.
- [`03-vmd-configure-debian.patch`](patches/03-vmd-configure-debian.patch): `vmd/configure` settings. It installs into `debian/<package>/usr/lib/vmd2` with a `/bin/sh` launcher, uses Ubuntu's FLTK, libpng and Python 3.14, takes CUDA from `VMD_CUDA_DIR` with `VMD_NVCC_CCBIN` as `nvcc`'s host compiler, and leaves out the `sm_100` (Blackwell) GPU target, which needs CUDA 12.8 or newer.

To build a different VMD branch, clone that instead and apply the patches again; a hunk that no longer applies points at what has changed upstream.

Before building, add your own entry at the top of `debian/changelog` (`dch -i` does this) and change the `Maintainer` line of `debian/control`, so that the packages carry your name.

## Build the packages

```bash
debuild -b -us -uc
```

This compiles the plugins, VMD without CUDA (`vmd2/`), VMD with CUDA and OptiX (`vmd2-cuda/`) and the Python module (`vmd2-python/`), and puts the `.deb` files one directory up.
`-b` builds only the binary packages; a source package would also include the `vmd` and `plugins` git histories.
The install step reports that `ug.pdf` and the `stride`, `surf` and `tachyon` binaries for `LINUXAMD64` could not be copied. That is expected: those programs come from Ubuntu and the PPA instead.

To check that a single toolkit was used, every `nvcc` line in the build log should start with `/usr/bin/nvcc -ccbin /usr/lib/nvidia-cuda-toolkit/bin/g++`, and no CUDA directory under `/usr/local` should appear:

```bash
grep -c '/usr/bin/nvcc -ccbin /usr/lib/nvidia-cuda-toolkit/bin/g++' ../vmd2_*_amd64.build
grep -o -E '/usr/local/cuda[^ ]*' ../vmd2_*_amd64.build | sort -u   # should print nothing
```

To install directly:

```bash
cd ..
sudo apt install ./vmd2-cuda_*_amd64.deb ./vmd2-plugins_*_amd64.deb
```

`vmd2` is then on your path. On a machine with an NVIDIA GPU, the startup messages should include "Detected 1 available CUDA accelerator" and "Detected 1 available OptiX ray tracing accelerator".

## Sign the packages

To put the packages in an apt repository, sign them with your [gpg key](https://help.ubuntu.com/community/GnuPrivacyGuardHowto):

```bash
debsign ../vmd2_*_amd64.changes
```

`debsign` picks the key that matches the name and email of the newest `debian/changelog` entry; use `-k <fingerprint>` to choose another.
Over ssh, the default graphical passphrase prompt opens on the remote machine's own screen, where nobody sees it, and the signing times out. Ask for the passphrase in the terminal instead:

```bash
GPG_TTY=$(tty) debsign -p 'gpg --pinentry-mode loopback' ../vmd2_*_amd64.changes
```

## Add the packages to a repository

If you want to host these packages so that multiple computers keep up to date via apt, it can be useful to create your own repository.
A lot of the setup comes from the [Debian manual](https://wiki.debian.org/DebianRepository/SetupWithReprepro).
With the setup complete, the commands to add the newly built packages to the repository are something like this:

```bash
cd /var/www/repos/apt/ubuntu/
sudo reprepro includedeb resolute ~/vmd2_2.0.1~rc3_amd64.deb
sudo reprepro includedeb resolute ~/vmd2-cuda_2.0.1~rc3_amd64.deb
sudo reprepro includedeb resolute ~/vmd2-plugins_2.0.1~rc3_amd64.deb
```

`reprepro` refuses to add a version lower than the one already there (for example 2.0.1~rc3 over a 2.1.0 beta). To go back to a lower version, first remove the old one with `sudo reprepro remove resolute vmd2 vmd2-cuda vmd2-plugins`.
Machines that have the higher version installed will not move to the lower one by themselves; on each, run `sudo apt install --allow-downgrades vmd2-cuda=<version> vmd2-plugins=<version>`.
