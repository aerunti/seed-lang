# Technical Specification

Link the product goals in [PRD.md](PRD.md). This document describes *how* the
project works and must be updated before a tag.

## 1. Overview

What the system does and the main components.

## 2. Architecture

Modules, data flow and boundaries. Record non-obvious choices in
[DECISIONS.md](DECISIONS.md).

## 3. Data model

Types, invariants, ownership and lifecycle.

## 4. Interfaces

Public functions, commands, file formats, protocols or APIs. Include error
codes and compatibility notes.

## 5. Error handling

What is recoverable (`Result`/`Option`) and what is fatal. What does the user
see?

## 6. Security

Trust boundaries, untrusted input, secrets, resource limits and failure modes.

## 7. Performance

Budgets, expected load, benchmarks and known limits.

## 8. Compatibility and migration

Versioning rules, deprecations and data/schema migrations.

## 9. Test strategy

Unit and e2e coverage, fixtures, determinism and the commands that must pass.

## 10. Open questions

- [ ] ...
