#include "airinputs.h"

#include <QCoreApplication>
#include <QMap>
#include <QScopedValueRollback>
#include <QSet>
#include <QTimer>
#include <cmath>
#include <cstring>
#include <map>
#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>

namespace {
constexpr int frame=2*sizeof(float), block=AirMix::frames*frame;
}

void AirBuffer::push(const void *data,int bytes) {
    if(!data || bytes<frame)return;
    const auto *samples=static_cast<const char *>(data);
    bytes-=bytes%frame;
    QMutexLocker guard(&m_lock);
    // Bound latency if rendering stalls. Never hold an old conversation
    // for later playback or split a stereo sample when trimming the FIFO.
    constexpr int limit=block*20;
    const int size=std::min(bytes,limit);
    m_audio.append(samples+bytes-size,size);
    if(m_audio.size()>limit)m_audio.remove(0,m_audio.size()-limit);
}

void AirBuffer::add(float *stereo) {
    QMutexLocker guard(&m_lock);
    if(!m_buffered && m_audio.size()<block*6)return;
    const int bytes=std::min<qsizetype>(block,m_audio.size());
    for(int i=0;i<bytes/int(sizeof(float));++i) {
        float x;
        std::memcpy(&x,m_audio.constData()+i*sizeof(float),sizeof(float));
        if(std::isfinite(x) && std::abs(x)<1.e10f)stereo[i]+=x;
    }
    m_audio.remove(0,bytes);
    m_buffered=bytes==block;
}

void AirBuffer::clear() {
    QMutexLocker guard(&m_lock);
    m_audio.clear();
    m_buffered=false;
}

void AirFeeds::clear() const {
    if(mic)mic->clear();
    for(const auto &buffer:desktop)buffer->clear();
}

QString AirSource::label() const {
    for(const auto &entry:m_choices) {
        const auto item=entry.toMap();
        if(item["key"]==m_target)return item["label"].toString();
    }
    return {};
}

void AirSource::setTarget(const QString &key) {
    if(m_enabled || m_target==key)return;
    m_target=key;
    if(label().isEmpty())m_target.clear();
    m_error.clear();
    emit changed();
}

void AirSource::setEnabled(bool value) {
    if(value==m_enabled || (value && label().isEmpty()))return;
    m_enabled=value;
    m_muted=false;
    m_error.clear();
    emit changed();
}

void AirSource::setMuted(bool value) {
    if(!m_enabled || value==m_muted)return;
    m_muted=value;
    emit changed();
}

void AirSource::setGain(double value) {
    if(!std::isfinite(value))return;
    value=std::round(qBound(-36.,value,12.)*2.)/2.;
    if(m_gain==value)return;
    m_gain=value;
    emit changed();
}

void AirSource::fail(const QString &message) {
    m_enabled=m_muted=false;
    m_error=message;
    emit changed();
    emit failed(message);
}

void AirSource::populate(QVariantList choices) {
    if(choices==m_choices)return;
    m_choices=std::move(choices);
    if(!m_target.isEmpty() && label().isEmpty()) {
        m_target.clear();
        if(m_enabled) {
            fail(tr("Audio input disconnected. Choose a source to add it again."));
            return;
        }
    }
    emit changed();
}

// A single native PipeWire connection watches the registry. Only explicitly
// opened nodes get capture streams, pinned by object serial (not a reusable
// node ID). Opening the chooser alone never starts a recording stream.
class AirInputs::Graph final : public QObject {
    struct Node {
        QString serial,name;
        bool mic=false;
    };
    struct Tap {
        Graph *owner;
        Node node;
        std::shared_ptr<AirBuffer> buffer=std::make_shared<AirBuffer>();
        pw_stream *stream=nullptr;
        pw_stream_events events{};
        spa_hook listener{};
        Tap(Graph *graph,const Node &source):owner(graph),node(source){}
        ~Tap() {
            if(!stream)return;
            spa_hook_remove(&listener);
            pw_stream_destroy(stream);
        }

        bool connectTo(pw_core *core) {
            const auto name=node.mic?"Gen Tracks microphone":"Gen Tracks desktop audio";
            auto *properties=pw_properties_new(
                PW_KEY_MEDIA_TYPE,"Audio",PW_KEY_MEDIA_CATEGORY,"Capture",PW_KEY_MEDIA_ROLE,"Production",
                PW_KEY_NODE_NAME,node.mic?"gen-tracks.mic":"gen-tracks.desktop",
                PW_KEY_TARGET_OBJECT,node.serial.toUtf8().constData(),PW_KEY_NODE_LATENCY,"960/48000",
                PW_KEY_NODE_DONT_RECONNECT,"true","node.dont-fallback","true","node.dont-move","true",nullptr);
            stream=pw_stream_new(core,name,properties);
            if(!stream)return false;
            events.version=PW_VERSION_STREAM_EVENTS;
            events.state_changed=[](void *data,pw_stream_state,pw_stream_state state,const char *) {
                if(state!=PW_STREAM_STATE_ERROR && state!=PW_STREAM_STATE_UNCONNECTED)return;
                auto *tap=static_cast<Tap *>(data);
                auto *graph=tap->owner;
                QMetaObject::invokeMethod(graph,[graph,id=tap->node.serial,buffer=tap->buffer] {
                    const auto it=graph->taps.find(id);
                    if(it!=graph->taps.end() && it->second->buffer==buffer)
                        graph->broken(it->second->node.mic);
                },Qt::QueuedConnection);
            };
            // No RT_PROCESS flag. These callbacks run on the PipeWire loop,
            // never the real-time driver and never the Qt render thread.
            events.process=[](void *data) {
                auto *tap=static_cast<Tap *>(data);
                auto *chunk=pw_stream_dequeue_buffer(tap->stream);
                if(!chunk)return;
                if(chunk->buffer->n_datas) {
                    const auto &plane=chunk->buffer->datas[0];
                    if(plane.data && plane.chunk && plane.chunk->offset<plane.maxsize) {
                        const auto bytes=std::min(plane.maxsize-plane.chunk->offset,plane.chunk->size);
                        tap->buffer->push(static_cast<const char *>(plane.data)+plane.chunk->offset,bytes);
                    }
                }
                pw_stream_queue_buffer(tap->stream,chunk);
            };
            pw_stream_add_listener(stream,&listener,&events,this);
            uint8_t storage[1024];
            spa_pod_builder builder=SPA_POD_BUILDER_INIT(storage,sizeof(storage));
            spa_audio_info_raw audio{};
            audio.format=SPA_AUDIO_FORMAT_F32;
            audio.rate=48000;
            audio.channels=2;
            audio.position[0]=SPA_AUDIO_CHANNEL_FL;
            audio.position[1]=SPA_AUDIO_CHANNEL_FR;
            const spa_pod *format=spa_format_audio_raw_build(&builder,SPA_PARAM_EnumFormat,&audio);
            const auto flags=pw_stream_flags(PW_STREAM_FLAG_AUTOCONNECT|PW_STREAM_FLAG_MAP_BUFFERS|
                                             PW_STREAM_FLAG_DONT_RECONNECT);
            return pw_stream_connect(stream,PW_DIRECTION_INPUT,PW_ID_ANY,flags,&format,1)>=0;
        }
    };
public:
    explicit Graph(AirInputs *owner):inputs(owner){}
    ~Graph() override {
        if(running)pw_thread_loop_stop(loop);
        taps.clear();
        if(registry)pw_proxy_destroy(reinterpret_cast<pw_proxy *>(registry));
        if(core)pw_core_disconnect(core);
        if(context)pw_context_destroy(context);
        if(loop)pw_thread_loop_destroy(loop);
    }
    bool start() {
        static const bool initialized=[] {pw_init(nullptr,nullptr);return true;}();
        Q_UNUSED(initialized)
        loop=pw_thread_loop_new("gen-tracks-inputs",nullptr);
        if(!loop)return false;
        context=pw_context_new(pw_thread_loop_get_loop(loop),nullptr,0);
        if(!context)return false;
        core=pw_context_connect(context,pw_properties_new(PW_KEY_APP_NAME,"Gen Tracks",nullptr),0);
        if(!core)return false;
        events.version=PW_VERSION_CORE_EVENTS;
        events.error=[](void *data,uint32_t id,int,int code,const char *) {
            if(id!=PW_ID_CORE || code!=-EPIPE)return;
            auto *graph=static_cast<Graph *>(data);
            QMetaObject::invokeMethod(graph,[graph]{graph->inputs->lost();},Qt::QueuedConnection);
        };
        pw_core_add_listener(core,&listener,&events,this);
        registry=pw_core_get_registry(core,PW_VERSION_REGISTRY,0);
        if(!registry)return false;
        changes.version=PW_VERSION_REGISTRY_EVENTS;
        changes.global=[](void *data,uint32_t id,uint32_t,const char *type,uint32_t,const spa_dict *props) {
            if(props)static_cast<Graph *>(data)->added(id,type,props);
        };
        changes.global_remove=[](void *data,uint32_t id) {
            auto *graph=static_cast<Graph *>(data);
            graph->ownClients.remove(id);
            QMetaObject::invokeMethod(graph,[graph,id] {
                if(graph->nodes.remove(id))graph->refresh();
            },Qt::QueuedConnection);
        };
        pw_registry_add_listener(registry,&watch,&changes,this);
        running=pw_thread_loop_start(loop)==0;
        if(running)refresh();
        return running;
    }
    AirFeeds feeds() const {
        AirFeeds feeds;
        for(const auto &entry:taps) {
            const auto &tap=entry.second;
            if(tap->node.mic)feeds.mic=tap->buffer;
            else feeds.desktop.append(tap->buffer);
        }
        return feeds;
    }
    void sync() {
        // Desktop capture taps playback streams before the hardware mixer.
        // A speaker loopback would include the monitor and duplicate music.
        QMap<QString,Node> wanted;
        for(const auto &node:nodes) {
            const auto *source=node.mic?inputs->mic():inputs->desktop();
            if(source->open() && (source->target()==node.serial || source->target()=="all"))
                wanted.insert(node.serial,node);
        }
        bool micFailed=false,desktopFailed=false;
        pw_thread_loop_lock(loop);
        for(auto it=taps.begin();it!=taps.end();) {
            if(!wanted.contains(it->first))it=taps.erase(it);
            else ++it;
        }
        for(const auto &node:wanted) {
            if(taps.count(node.serial))continue;
            auto tap=std::make_unique<Tap>(this,node);
            if(tap->connectTo(core))taps.emplace(node.serial,std::move(tap));
            else (node.mic?micFailed:desktopFailed)=true;
        }
        if(micFailed || desktopFailed) {
            for(auto it=taps.begin();it!=taps.end();) {
                if(it->second->node.mic?micFailed:desktopFailed)it=taps.erase(it);
                else ++it;
            }
        }
        pw_thread_loop_unlock(loop);
        if(micFailed)broken(true);
        if(desktopFailed)broken(false);
    }
private:
    void broken(bool mic) {
        auto *source=mic?inputs->mic():inputs->desktop();
        source->fail(mic?tr("Microphone unavailable. Check its connection and access."):
                         tr("Desktop audio stopped. Select a playing app and try again."));
    }
    void added(uint32_t id,const char *type,const spa_dict *props) {
        const auto field=[&](const char *key){return QString::fromUtf8(spa_dict_lookup(props,key));};
        if(!std::strcmp(type,PW_TYPE_INTERFACE_Client)) {
            if(field(PW_KEY_SEC_PID).toLongLong()==QCoreApplication::applicationPid())
                ownClients.insert(id);
            return;
        }
        if(std::strcmp(type,PW_TYPE_INTERFACE_Node))return;
        const auto kind=field(PW_KEY_MEDIA_CLASS);
        const bool mic=kind=="Audio/Source" || kind=="Audio/Source/Virtual";
        if(!mic && kind!="Stream/Output/Audio")return;
        if(ownClients.contains(field(PW_KEY_CLIENT_ID).toUInt()))return;
        auto name=field(mic?PW_KEY_NODE_DESCRIPTION:PW_KEY_APP_NAME);
        if(name.isEmpty())name=field(PW_KEY_NODE_NAME);
        const auto serial=field(PW_KEY_OBJECT_SERIAL);
        if(!serial.toULongLong() || name.isEmpty())return;
        if(!mic && (name=="Gen Tracks" || name=="gen-tracks" ||
                   name==QCoreApplication::applicationName()))return;
        QMetaObject::invokeMethod(this,[this,id,node=Node{serial,name.simplified().left(160),mic}] {
            nodes[id]=node;
            refresh();
        },Qt::QueuedConnection);
    }
    void refresh() {
        QVariantList mics,apps;
        apps.append(QVariantMap{{"key","all"},{"label",tr("All other apps")}});
        QMap<QString,int> counts;
        for(const auto &node:nodes)counts[node.name]++;
        for(const auto &node:nodes) {
            const auto name=counts[node.name]>1?node.name+" · "+node.serial:node.name;
            (node.mic?mics:apps).append(QVariantMap{{"key",node.serial},{"label",name}});
        }
        inputs->mic()->populate(mics);
        inputs->desktop()->populate(apps);
    }
    AirInputs *inputs;
    pw_thread_loop *loop=nullptr;
    pw_context *context=nullptr;
    pw_core *core=nullptr;
    pw_registry *registry=nullptr;
    pw_core_events events{};
    pw_registry_events changes{};
    spa_hook watch{},listener{};
    bool running=false;
    QSet<uint32_t> ownClients; // PipeWire loop only
    QMap<uint32_t,Node> nodes; // Qt thread only
    std::map<QString,std::unique_ptr<Tap>> taps;
};

AirInputs::AirInputs(QObject *parent):QObject(parent) {
    for(auto *source:{&m_mic,&m_desktop}) {
        connect(source,&AirSource::changed,this,&AirInputs::update);
        connect(source,&AirSource::failed,this,&AirInputs::failed);
    }
}
AirInputs::~AirInputs()=default;

AirFeeds AirInputs::feeds() const {
    return m_graph?m_graph->feeds():AirFeeds{};
}

void AirInputs::watch(bool visible) {
    m_watching=visible;
    if(visible && !m_graph) {
        m_error.clear();
        m_graph=std::make_unique<Graph>(this);
        if(!m_graph->start()){lost();return;}
    }
    update();
}

void AirInputs::reset() {
    m_mic.setEnabled(false);
    m_desktop.setEnabled(false);
    update();
}

void AirInputs::update() {
    if(m_updating)return;
    QScopedValueRollback guard(m_updating,true);
    if(m_graph) {
        m_graph->sync();
        if(!m_watching && !m_mic.enabled() && !m_desktop.enabled()) {
            // A device removal may have triggered update inside a callback.
            QTimer::singleShot(0,this,[this] {
                if(m_watching || m_mic.enabled() || m_desktop.enabled())return;
                m_graph.reset();
                m_mic.populate({});
                m_desktop.populate({});
            });
        }
    }
    emit changed();
}

void AirInputs::lost() {
    m_graph.reset();
    m_error=tr("Cannot reach PipeWire. Check your audio service and reopen Inputs.");
    reset();
    m_mic.populate({});
    m_desktop.populate({});
    emit failed(m_error);
}
