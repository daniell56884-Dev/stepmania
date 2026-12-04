#ifndef ARCH_HOOKS_IOS_H
#define ARCH_HOOKS_IOS_H

#include "ArchHooks.h"

class ArchHooks_iOS: public ArchHooks
{
public:
	void Init();
	RString GetArchName() const { return "iOS"; }
	void DumpDebugInfo();
	bool GoToURL( RString sUrl );
	float GetDisplayAspectRatio();
	RString GetClipboard();
};

#ifdef ARCH_HOOKS
#error "More than one ArchHooks selected!"
#endif
#define ARCH_HOOKS ArchHooks_iOS

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
