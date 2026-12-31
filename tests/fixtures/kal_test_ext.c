/* Test shared-library fixture for KaleidoscopeSessionTest external C interop.
 * Build via: ./scripts/build-test-fixtures.sh
 */
#include <math.h>

static double g_last_hook_char = -1.0;
static int g_hook_calls = 0;

double kal_c_triple_plus(double x, double bias) {
    return x * 3.0 + bias;
}

double kal_c_hypot3(double a, double b, double c) {
    return sqrt(a * a + b * b + c * c);
}

double kal_custom_putchard_hook(double ch) {
    g_last_hook_char = ch;
    g_hook_calls += 1;
    return (double)g_hook_calls;
}

double kal_get_hook_state(void) {
    return g_last_hook_char * 100.0 + (double)g_hook_calls;
}

void kal_reset_hook_state(void) {
    g_last_hook_char = -1.0;
    g_hook_calls = 0;
}
