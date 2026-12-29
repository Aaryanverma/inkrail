# The application and its .NET runtime are already published and verified.
%global debug_package %{nil}
%global __os_install_post %{nil}

Name: inkrail
Version: %{inkrail_version}
Release: 1
Summary: An offline typewriter desk for letters
License: MIT AND OFL-1.1 AND LGPL-3.0-only AND LGPL-3.0-or-later
URL: https://github.com/Aaryanverma/inkrail
Source0: Inkrail-Linux-%{inkrail_arch}.tar.gz
Source1: inkrail.desktop
Source2: inkrail-app-icon.png
ExclusiveArch: x86_64 aarch64
AutoReqProv: no
Requires: gtk3, webkit2gtk4.1 >= 2.40, gstreamer1-plugins-good
Requires: libicu, openssl-libs, libstdc++, zlib, glibc >= 2.39

%description
An offline writing desk with typewriter sounds, local letter storage,
custom stationery, and text, Markdown, PDF and interactive HTML export.

%prep
%setup -q -n Inkrail-Linux-%{inkrail_arch}

%install
install -d %{buildroot}/opt/inkrail %{buildroot}%{_bindir}
cp -a . %{buildroot}/opt/inkrail/
ln -s /opt/inkrail/inkrail %{buildroot}%{_bindir}/inkrail
install -Dm644 %{SOURCE1} %{buildroot}%{_datadir}/applications/inkrail.desktop
install -Dm644 %{SOURCE2} %{buildroot}%{_datadir}/icons/hicolor/512x512/apps/inkrail.png

%files
/opt/inkrail
%{_bindir}/inkrail
%{_datadir}/applications/inkrail.desktop
%{_datadir}/icons/hicolor/512x512/apps/inkrail.png
