#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <X11/Xlib.h>
#define GLX_GLXEXT_PROTOTYPES
#include <GL/glx.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef EGLBoolean (EGLAPIENTRYP get_sync_values_fn)(
   EGLDisplay display, EGLSurface surface, EGLuint64KHR *ust,
   EGLuint64KHR *msc, EGLuint64KHR *sbc);
typedef EGLBoolean (EGLAPIENTRYP get_msc_rate_fn)(
   EGLDisplay display, EGLSurface surface, EGLint *numerator,
   EGLint *denominator);

static void
fail(const char *message)
{
   fprintf(stderr, "FAIL: %s (EGL error 0x%04x)\n", message, eglGetError());
   exit(EXIT_FAILURE);
}

static char *
read_shader(const char *path)
{
   FILE *file = fopen(path, "rb");
   if (!file) {
      perror(path);
      exit(EXIT_FAILURE);
   }
   if (fseek(file, 0, SEEK_END) != 0)
      exit(EXIT_FAILURE);
   long size = ftell(file);
   if (size < 0 || fseek(file, 0, SEEK_SET) != 0)
      exit(EXIT_FAILURE);
   char *source = malloc((size_t)size + 1);
   if (!source)
      exit(EXIT_FAILURE);
   if (fread(source, 1, (size_t)size, file) != (size_t)size)
      exit(EXIT_FAILURE);
   source[size] = '\0';
   fclose(file);
   return source;
}

static int
has_extension(const char *extensions, const char *name)
{
   size_t length = strlen(name);
   const char *position = extensions;
   while ((position = strstr(position, name)) != NULL) {
      if ((position == extensions || position[-1] == ' ') &&
          (position[length] == ' ' || position[length] == '\0'))
         return 1;
      position += length;
   }
   return 0;
}

static void
compile_shader(GLenum type, const char *path)
{
   char *source = read_shader(path);
   GLuint shader = glCreateShader(type);
   const char *const source_pointer = source;
   glShaderSource(shader, 1, &source_pointer, NULL);
   glCompileShader(shader);
   free(source);

   GLint compiled = GL_FALSE;
   glGetShaderiv(shader, GL_COMPILE_STATUS, &compiled);
   if (!compiled) {
      char log[16384];
      GLsizei length = 0;
      glGetShaderInfoLog(shader, sizeof(log), &length, log);
      fprintf(stderr, "FAIL: %s:\n%.*s\n", path, (int)length, log);
      exit(EXIT_FAILURE);
   }
   glDeleteShader(shader);
   printf("PASS: %s\n", path);
}

int
main(int argc, char **argv)
{
   if (argc != 3) {
      fprintf(stderr, "Usage: %s FRAGMENT_SHADER VERTEX_SHADER\n", argv[0]);
      return EXIT_FAILURE;
   }

   setvbuf(stdout, NULL, _IOLBF, 0);

   Display *xdisplay = XOpenDisplay(NULL);
   if (!xdisplay)
      fail("XOpenDisplay");
   int screen = DefaultScreen(xdisplay);
   Window window = XCreateSimpleWindow(
      xdisplay, RootWindow(xdisplay, screen), 0, 0, 64, 64, 0,
      BlackPixel(xdisplay, screen), BlackPixel(xdisplay, screen));
   XMapWindow(xdisplay, window);
   XSync(xdisplay, False);

   EGLDisplay display = eglGetDisplay((EGLNativeDisplayType)xdisplay);
   if (display == EGL_NO_DISPLAY)
      fail("eglGetDisplay");
   if (!eglInitialize(display, NULL, NULL))
      fail("eglInitialize");
   if (!eglBindAPI(EGL_OPENGL_ES_API))
      fail("eglBindAPI");

   static const EGLint config_attributes[] = {
      EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
      EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
      EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8,
      EGL_NONE
   };
   EGLConfig config;
   EGLint config_count = 0;
   if (!eglChooseConfig(display, config_attributes, &config, 1, &config_count) ||
       config_count != 1)
      fail("eglChooseConfig");

   static const EGLint context_attributes[] = {
      EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE
   };
   EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT,
                                         context_attributes);
   if (context == EGL_NO_CONTEXT)
      fail("eglCreateContext");
   EGLSurface surface = eglCreateWindowSurface(display, config, window, NULL);
   if (surface == EGL_NO_SURFACE)
      fail("eglCreateWindowSurface");
   if (!eglMakeCurrent(display, surface, surface, context))
      fail("eglMakeCurrent");

   printf("GL_VENDOR: %s\n", glGetString(GL_VENDOR));
   printf("GL_RENDERER: %s\n", glGetString(GL_RENDERER));
   printf("GL_VERSION: %s\n", glGetString(GL_VERSION));

   const char *gl_extensions = (const char *)glGetString(GL_EXTENSIONS);
   if (!gl_extensions ||
       !has_extension(gl_extensions, "GL_EXT_shader_texture_lod"))
      fail("GL_EXT_shader_texture_lod is not advertised");
   compile_shader(GL_FRAGMENT_SHADER, argv[1]);
   compile_shader(GL_VERTEX_SHADER, argv[2]);

   const char *egl_extensions = eglQueryString(display, EGL_EXTENSIONS);
   if (!egl_extensions ||
       !has_extension(egl_extensions, "EGL_CHROMIUM_sync_control"))
      fail("EGL_CHROMIUM_sync_control is not advertised");
   get_sync_values_fn get_sync_values =
      (get_sync_values_fn)eglGetProcAddress("eglGetSyncValuesCHROMIUM");
   if (!get_sync_values)
      fail("eglGetSyncValuesCHROMIUM is unavailable");
   if (!eglSwapBuffers(display, surface))
      fail("eglSwapBuffers");

   EGLuint64KHR ust = 0, msc = 0, sbc = 0;
   if (!get_sync_values(display, surface, &ust, &msc, &sbc))
      fail("eglGetSyncValuesCHROMIUM");
   printf("SYNC: UST=%llu MSC=%llu SBC=%llu\n",
          (unsigned long long)ust, (unsigned long long)msc,
          (unsigned long long)sbc);
   if (msc == 0)
      fail("eglGetSyncValuesCHROMIUM returned an invalid zero MSC");

   if (!has_extension(egl_extensions, "EGL_ANGLE_sync_control_rate"))
      fail("EGL_ANGLE_sync_control_rate is not advertised");
   get_msc_rate_fn get_msc_rate =
      (get_msc_rate_fn)eglGetProcAddress("eglGetMscRateANGLE");
   if (!get_msc_rate)
      fail("eglGetMscRateANGLE is unavailable");
   EGLint egl_numerator = 0, egl_denominator = 0;
   if (!get_msc_rate(display, surface, &egl_numerator, &egl_denominator))
      fail("eglGetMscRateANGLE");
   printf("EGL_MSC_RATE: %d/%d\n", egl_numerator, egl_denominator);
   if (egl_numerator <= 0 || egl_denominator <= 0)
      fail("eglGetMscRateANGLE returned an invalid rate");

   static const int glx_config_attributes[] = {
      GLX_X_RENDERABLE, 1,
      GLX_DRAWABLE_TYPE, GLX_WINDOW_BIT,
      GLX_RENDER_TYPE, GLX_RGBA_BIT,
      GLX_DOUBLEBUFFER, 1,
      None
   };
   int glx_config_count = 0;
   GLXFBConfig *glx_configs = glXChooseFBConfig(
      xdisplay, screen, glx_config_attributes, &glx_config_count);
   if (!glx_configs || glx_config_count == 0)
      fail("glXChooseFBConfig");
   GLXContext glx_context = glXCreateNewContext(
      xdisplay, glx_configs[0], GLX_RGBA_TYPE, NULL, True);
   if (!glx_context)
      fail("glXCreateNewContext");
   GLXWindow glx_window = glXCreateWindow(xdisplay, glx_configs[0], window, NULL);
   if (!glx_window)
      fail("glXCreateWindow");
   PFNGLXGETMSCRATEOMLPROC glx_get_msc_rate =
      (PFNGLXGETMSCRATEOMLPROC)glXGetProcAddressARB(
         (const GLubyte *)"glXGetMscRateOML");
   if (!glx_get_msc_rate)
      fail("glXGetMscRateOML is unavailable");
   int32_t glx_numerator = 0, glx_denominator = 0;
   if (!glx_get_msc_rate(xdisplay, glx_window,
                         &glx_numerator, &glx_denominator))
      fail("glXGetMscRateOML");
   printf("GLX_MSC_RATE: %d/%d\n", glx_numerator, glx_denominator);
   if (glx_numerator <= 0 || glx_denominator <= 0)
      fail("glXGetMscRateOML returned an invalid rate");
   glXDestroyWindow(xdisplay, glx_window);
   glXDestroyContext(xdisplay, glx_context);
   XFree(glx_configs);
   puts("PASS: shaders, EGL sync, EGL refresh rate, and GLX refresh rate");

   eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
   eglDestroyContext(display, context);
   eglDestroySurface(display, surface);
   eglTerminate(display);
   XDestroyWindow(xdisplay, window);
   XCloseDisplay(xdisplay);
   return EXIT_SUCCESS;
}
