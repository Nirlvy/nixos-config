# WPS Office Simplified Chinese UI resources

This package builds with `nix build .#wps-office-mui-zh-cn`. It fetches
Kingsoft's original Chinese WPS Office 11.1.0.11723 installer from the Ubuntu
Kylin mirrors and extracts only the Simplified Chinese UI resources. No installer
scripts are run. The matching international overlay consumes this output.
Runtime still installs `wpsoffice-cn` and does not require this package.

The asset is pinned to a SHA-256 and the extraction was compared byte for byte
with the old vendored resource tree. When changing versions, check the
international release version, the extracted path, and the actual UI.

Do not put this package or a closure containing it in the public Cachix.
These are proprietary WPS resources and public redistribution is restricted
under the [WPS license](https://privacy.wps.cn/policies/eula/WPS-Office-common).
The Nix store keeps the built result locally. Only use a shared binary cache
if the applicable license permits that distribution.
