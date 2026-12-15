// swift-tools-version: 6.0
import PackageDescription
let package = Package(name:"Probe", platforms:[.macOS("27.2")], targets:[.executableTarget(name:"Probe",path:"Sources")],swiftLanguageModes:[.v5])
