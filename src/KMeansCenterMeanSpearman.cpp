//
// Created by aviezerl on 6/5/17.
//

#include "KMeansCenterMeanSpearman.h"
#include "AParamStat.h"

//We could have save the ranking of the center and cut some running time here.
float KMeansCenterMeanSpearman::dist(const vector<float> &x)
{
    // dist() is called from several threads at once, so the rank buffers must not be shared
    thread_local vector<float> rank1;
    thread_local vector<float> rank2;
    double pv;
    return(-spearman(x, m_center, rank1, rank2, pv));
}

