# Target image
# ------------

ARG OS_TYPE
ARG OS_VERSION
FROM ${OS_TYPE}:${OS_VERSION}
ARG OS_TYPE

# specify which node models this image can handle
LABEL walt.node.models=pc-x86-64

# specify min walt server version needed
LABEL walt.server.minversion=5

# prepare and run customization
COPY overlays/generic overlays/${OS_TYPE} overlays/ipxe \
     overlays/spec-ipxe-nbfs overlays/walt-node \
     overlays/pc overlays/pc-${OS_TYPE} overlays/nbfs-dkms /
# Downloaded packages and package lists are kept in a docker build cache
# mount (see customize-packages.sh).
RUN --mount=type=cache,id=apt-pc-x86-64-debian,target=/tmp/walt-apt-cache,sharing=locked \
    nice /root/customize.sh pc-x86-64

# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh
