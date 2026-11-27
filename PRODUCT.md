# Product

<!-- impeccable:product-schema 1 -->

## Platform

原生 macOS 桌面应用。

## Users

用户在 Mac 上管理自己的远程连接、在终端里工作，并传输远程文件。

## Product Purpose

把远程连接和本地终端放在同一个工作区，减少重复登录，让断线后恢复工作更容易。

## Stack

SwiftUI 和 AppKit 提供桌面界面。SwiftTerm 提供终端，系统 OpenSSH 提供 SSH。可选协议按需要调用独立工具。

## Capabilities and Constraints

连接设置保存在当前 macOS 用户目录。SSH 保活、Mosh 网络漫游和 tmux 会话恢复在界面上各自说明。程序采用自己的名称和界面。
