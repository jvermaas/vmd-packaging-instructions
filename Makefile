DESTDIR=$(shell pwd)
ARCH=$(shell getconf LONG_BIT)
VMDVER="2.0.1-rc3"
# CUDA toolkit for vmd2-cuda: Ubuntu's nvidia-cuda-toolkit, which provides
# nvcc, the headers and cudart_static in one place.  nvcc's host compiler is
# Ubuntu's wrapper, which runs a GCC version that toolkit supports.
VMD_CUDA_DIR=/usr
VMD_NVCC_CCBIN=/usr/lib/nvidia-cuda-toolkit/bin/g++
# OptiX SDK headers (liboptix-dev installs them in /usr/include)
VMD_OPTIX_DIR=/usr
OPTIX= LIBOPTIX OPTIXRTRT 
OSPRAY=  
ifeq ($(ARCH),64)
	PLUGINTEXT=LINUXAMD64
	#OPTIX=LIBOPTIX #Uncomment this if you want to add in the OptiX renderer. 
	#OSPRAY=LIBOSPRAY2 #Uncomment this if you want to add in the OSPRAY renderer.
else
	PLUGINTEXT=LINUX
endif
PLUGINDIR=$(DESTDIR)/../vmd2-plugins/usr/lib/vmd2/plugins
PLUGINBINDIR=$(DESTDIR)/../vmd2-plugins/usr/bin
TCL_INCLUDE_DIR=/usr/include/tcl8.6/
TCL_LIBRARY_DIR=/usr/lib/x86_64-linux-gnu
TK_INCLUDE_DIR=/usr/include/tcl8.6/
TK_LIBRARY_DIR=/usr/lib/x86_64-linux-gnu
PYTHON_INCLUDE_DIR=/usr/include/python3.14
NUMPY_INCLUDE_DIR=/usr/lib/x86_64-linux-gnu/python3-numpy/numpy/_core/include
# The importable Python module (vmd.so) for Jupyter kernels: a headless SHARED
# configure.  An extension module must not link libpython (Debian's and conda's
# python3 are statically linked), hence PYTHON_LIBS.
PYTHONMODULE=$(PLUGINTEXT) EGLPBUFFER IMD ZLIB LIBPNG NETCDF TCL PYTHON PTHREADS NUMPY COLVARS FASTPBC SHARED
export
all: compileplugins compilevmd

compileplugins:
	cd plugins; make $(PLUGINTEXT) TCLINC=-I/usr/include/tcl8.6 TCLLIB=-L/usr/lib \
	NETCDFLIB=-L/usr/lib NETCDFINC=-I/usr/include/ -j ; make distrib PLUGINDIR=$(DESTDIR)/vmd/plugins ; \
	# TNGLIB=-L/usr/local/lib TNGINC=-I/usr/local/include
copyvmd:
	cp -r vmd vmd2
	cp -r vmd vmd2-cuda
	cp -r vmd vmd2-python

compilevmd: copyvmd
	cd vmd2; \
	./configure $(PLUGINTEXT) OPENGL TK FLTK IMD ACTC XINERAMA LIBTACHYON ZLIB LIBPNG NETCDF TCL PYTHON PTHREADS NUMPY COLVARS FASTPBC $(OSPRAY) ; \
	cd src ; make -j
	cd vmd2-cuda; \
	./configure $(PLUGINTEXT) OPENGL TK FLTK IMD ACTC XINERAMA LIBTACHYON ZLIB LIBPNG NETCDF TCL PYTHON PTHREADS NUMPY COLVARS FASTPBC $(OSPRAY) CUDA  $(OPTIX); \
	cd src ; make -j
	$(MAKE) compilepython

compilepython:
	cd vmd2-python; \
	PYTHON_LIBS="-lpthread" ./configure $(PYTHONMODULE) ; \
	cd src ; make -j

installplugins:
	@echo "Destination Directory:"
	@echo $(DESTDIR)
	@echo $(PLUGINDIR)
	cd plugins ; make distrib
	
	
installvmd:
	cd vmd2/src; make install
	cd vmd2-cuda/src; make install

# vmd.so beside the VMD tree (not on the default sys.path), and a Jupyter
# kernel that puts it there and sets what the startup script would.
installpython:
	for p in vmd2 vmd2-cuda; do \
	  mkdir -p debian/$$p/usr/lib/vmd2/python debian/$$p/usr/share/jupyter/kernels/vmd2 ; \
	  cp vmd2-python/$(PLUGINTEXT)/vmd.so debian/$$p/usr/lib/vmd2/python/vmd.so ; \
	  cp debian/vmd2-kernel.json debian/$$p/usr/share/jupyter/kernels/vmd2/kernel.json ; \
	done

install: installplugins installvmd installpython
	mkdir -p debian/vmd2/usr/share/pixmaps/
	mkdir -p debian/vmd2-cuda/usr/share/pixmaps/
	cp vmd.png debian/vmd2/usr/share/pixmaps/vmd2.png
	cp vmd.png debian/vmd2-cuda/usr/share/pixmaps/vmd2.png
	mkdir -p debian/vmd2/usr/share/applications/
	mkdir -p debian/vmd2-cuda/usr/share/applications/
	cp debian/vmd.desktop debian/vmd2/usr/share/applications/vmd2.desktop
	cp debian/vmd.desktop debian/vmd2-cuda/usr/share/applications/vmd2.desktop
	
clean:
	cd plugins; make clean ; cd ../vmd ; rm -rf plugins; cd src; make veryclean ; \
	cd ../.. ; rm -rf vmd2-cuda ; rm -rf vmd2 ; rm -rf vmd2-python
