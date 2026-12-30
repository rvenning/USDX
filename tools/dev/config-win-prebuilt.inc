{*****************************************************************
 * Config for developer builds on Windows without MSYS2, matching the
 * DLLs shipped with the official 2026.9.0 release.
 * tools/dev/build-win.sh copies this to src/config-win.inc.
 *****************************************************************}
{$IF Defined(IncludeConstants)}
  lua_lib_name = 'lua55';
  LUA_VERSION_INT     = 5005000;
  LUA_VERSION_RELEASE = '0';
  LUA_VERSION_MINOR   = '5';
  LUA_VERSION_MAJOR   = '5';
  LUA_VERSION         = '5.5.0';
  LUA_INTEGER_BITS    = 64;

  SDL2_VERSION_MAJOR   = 2;
  SDL2_VERSION_MINOR   = 32;
  SDL2_VERSION_RELEASE = 10;
  SDL2_VERSION_INT     = 2032010;
{$IFEND}

{$DEFINE HaveFFmpeg}
{$IF Defined(HaveFFmpeg)}
  {$MACRO ON}
  {$IFNDEF FFMPEG_DIR}
    {$DEFINE FFMPEG_DIR := 'ffmpeg-9.0'}
  {$ENDIF}
  {$IF Defined(IncludeConstants)}
    FFMPEG_VERSION_INT = 9001000;
    av__codec = 'avcodec-63';
    LIBAVCODEC_VERSION_MAJOR   = 63;
    LIBAVCODEC_VERSION_MINOR   = 1;
    LIBAVCODEC_VERSION_RELEASE = 102;
    av__format = 'avformat-63';
    LIBAVFORMAT_VERSION_MAJOR   = 63;
    LIBAVFORMAT_VERSION_MINOR   = 1;
    LIBAVFORMAT_VERSION_RELEASE = 102;
    av__util = 'avutil-61';
    LIBAVUTIL_VERSION_MAJOR   = 61;
    LIBAVUTIL_VERSION_MINOR   = 1;
    LIBAVUTIL_VERSION_RELEASE = 102;
    sw__scale = 'swscale-10';
    LIBSWSCALE_VERSION_MAJOR   = 10;
    LIBSWSCALE_VERSION_MINOR   = 1;
    LIBSWSCALE_VERSION_RELEASE = 102;
    sw__resample = 'swresample-7';
    LIBSWRESAMPLE_VERSION_MAJOR   = 7;
    LIBSWRESAMPLE_VERSION_MINOR   = 1;
    LIBSWRESAMPLE_VERSION_RELEASE = 102;
  {$IFEND}
{$IFEND}

{$DEFINE HaveProjectM}
{$IF Defined(HaveProjectM) and Defined(IncludeConstants)}
  PROJECTM_VERSION_MAJOR   = 4;
  PROJECTM_VERSION_MINOR   = 1;
  PROJECTM_VERSION_RELEASE = 0;
  PROJECTM_VERSION_INT = 4001000;
{$IFEND}

{$DEFINE UseMIDIPort}
{$IF Defined(IncludeConstants)}
  porttime_lib_name = '';
{$IFEND}
{$DEFINE UseOpenCVWrapper}
