// swift-tools-version: 6.0
import PackageDescription
let package = Package(name:"PrePro", platforms:[.macOS(.v14)], targets:[
    .target(name:"PrePro",path:"Core"),
    .testTarget(name:"DomainTests",dependencies:["PrePro"],path:"Tests")
],swiftLanguageModes:[.v5])
